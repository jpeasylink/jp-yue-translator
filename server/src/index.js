// The middleman between the App and Claude / Azure Speech. It holds the two keys (Cloudflare Secrets), lets in only
// phones Apple has vouched for, and stops at the daily limits set in wrangler.jsonc.
import { verifyAttestation, verifyAssertion, unb64, utf8, sha256, same } from "./attest.js";
import { PRICES, usd, reserveUsd } from "./prices.js";
export { Ledger } from "./ledger.js";

const SESSION_MS = 6 * 3600e3, CHALLENGE_MS = 5 * 60e3;
const MAX_PROMPT = 60000, MAX_WAV = 44 + 32000 * 31;
const STATUS = { session: 401, attest: 403, unknown_device: 403, region: 403, too_fast: 429, device_budget: 429, total_budget: 429,
                 device_audio: 429, total_audio: 429, full: 429, bad_request: 400, not_found: 404, not_ready: 503, upstream_key: 502, upstream: 502 };

const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
const fail = (code, message = "") => json({ type: "error", error: { type: code, message: message || code } }, STATUS[code] ?? 500);
const hex = (u8) => [...u8].map((x) => x.toString(16).padStart(2, "0")).join("");
const ledger = (env) => env.LEDGER.get(env.LEDGER.idFromName("main"));

let challengeKey; // CryptoKey, kept while this Worker instance lives
async function hmac(env, text) {
  challengeKey ??= await crypto.subtle.importKey("raw", utf8(await ledger(env).challengeKey()), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(new Uint8Array(await crypto.subtle.sign("HMAC", challengeKey, utf8(text))));
}
async function newChallenge(env) {
  const body = Date.now() + "." + hex(crypto.getRandomValues(new Uint8Array(16)));
  return body + "." + (await hmac(env, body));
}
async function goodChallenge(env, c) {
  if (typeof c !== "string" || c.length > 200) return false;
  const at = c.lastIndexOf("."), body = c.slice(0, at), age = Date.now() - Number(body.split(".")[0]);
  return age >= 0 && age < CHALLENGE_MS && same(utf8(await hmac(env, body)), utf8(c.slice(at + 1)));
}

async function openSession(env, device) {
  const token = hex(crypto.getRandomValues(new Uint8Array(32)));
  await ledger(env).openSession(hex(await sha256(utf8(token))), device, SESSION_MS);
  return json({ token, expires: Date.now() + SESSION_MS });
}
async function tokenHash(req) {
  const m = /^Bearer ([0-9a-f]{64})$/.exec(req.headers.get("authorization") ?? "");
  return m ? hex(await sha256(utf8(m[1]))) : "";
}

async function attest(req, env) {
  const b = await req.json();
  if (typeof b.keyId !== "string" || b.keyId.length > 64 || typeof b.attestation !== "string" || b.attestation.length > 40000) return fail("bad_request");
  if (!(await goodChallenge(env, b.challenge))) return fail("attest", "challenge");
  let pub;
  try {
    pub = await verifyAttestation({ keyId: b.keyId, attestation: unb64(b.attestation), clientData: utf8(b.challenge), appId: env.APP_ID });
  } catch (e) { console.log("attestation refused:", e.message); return fail("attest", e.message); }
  const r = await ledger(env).register(b.keyId, pub);
  if (r === "full") return fail("full");
  if (r === "known") return fail("attest", "already registered");
  return openSession(env, b.keyId);
}

async function session(req, env) {
  const b = await req.json();
  // local testing only: DEV_TOKEN is never set on Cloudflare (it lives in server/.dev.vars, which git ignores)
  if (env.DEV_TOKEN && b.dev === env.DEV_TOKEN) return openSession(env, "dev-simulator");
  if (typeof b.keyId !== "string" || b.keyId.length > 64 || typeof b.assertion !== "string" || b.assertion.length > 8000) return fail("bad_request");
  if (!(await goodChallenge(env, b.challenge))) return fail("attest", "challenge");
  const d = await ledger(env).device(b.keyId);
  if (!d) return fail("unknown_device");
  let counter;
  try {
    counter = await verifyAssertion({ assertion: unb64(b.assertion), clientData: utf8(b.challenge), publicKey: d.pub, appId: env.APP_ID, counter: d.counter });
  } catch (e) { console.log("assertion refused:", e.message); return fail("attest", e.message); }
  if (!(await ledger(env).bump(b.keyId, counter))) return fail("attest", "counter");
  return openSession(env, b.keyId);
}

async function messages(req, env, ctx) {
  if (!env.ANTHROPIC_KEY) return fail("not_ready", "ANTHROPIC_KEY");
  const b = await req.json();
  // the App sends only these three things; the rest of the request is fixed here
  if (!Object.hasOwn(PRICES, b.model) || !["low", "medium", "high"].includes(b.effort) || typeof b.prompt !== "string" || !b.prompt) return fail("bad_request");
  if (b.prompt.length > MAX_PROMPT) return fail("bad_request", "too long");
  const rate = Number(env.HKD_PER_USD), held = reserveUsd(b.model, b.prompt) * rate;
  const L = ledger(env), r = await L.reserve(await tokenHash(req), held, 0);
  if (r.error) return fail(r.error);
  const gone = new AbortController();
  let up;
  try {
    up = await fetch((env.ANTHROPIC_BASE ?? "https://api.anthropic.com") + "/v1/messages", {
      method: "POST", signal: gone.signal,
      headers: { "content-type": "application/json", "x-api-key": env.ANTHROPIC_KEY, "anthropic-version": "2026-10-21" },
      body: JSON.stringify({ model: b.model, max_tokens: 16000, stream: true, output_config: { effort: b.effort }, messages: [{ role: "user", content: b.prompt }] }),
    });
  } catch (e) { await L.settle(r, -held); return fail("upstream", "network"); }
  if (up.status !== 200 || !up.body) {
    const raw = await up.text();
    await L.settle(r, -held);
    let m = "HTTP " + up.status;
    try { m = JSON.parse(raw).error.message; } catch {}
    console.log("claude", up.status, m);
    return fail(up.status === 401 ? "upstream_key" : "upstream", m);
  }
  // pass the stream on unchanged and read the token counts on the way
  const use = {}, dec = new TextDecoder(), reader = up.body.getReader();
  let tail = "", done;
  const settled = new Promise((ok) => (done = ok));
  ctx.waitUntil(settled);
  const read = (line) => {
    if (!line.startsWith("data:") || !line.includes('"usage"')) return;
    try { const e = JSON.parse(line.slice(5)); Object.assign(use, e.message?.usage, e.usage); if (e.type === "message_delta") use.final = true; } catch {}
  };
  const finish = async () => {
    // without the final count (phone hung up, stream broke) the estimate stays, or the tokens seen so far if higher
    const real = usd(b.model, use) * rate;
    try { await L.settle(r, use.final ? real - held : Math.max(0, real - held)); } finally { done(); }
  };
  const out = new ReadableStream({
    async pull(c) {
      try {
        const { done: end, value } = await reader.read();
        if (end) { read(tail); await finish(); c.close(); return; }
        tail += dec.decode(value, { stream: true });
        const lines = tail.split("\n");
        tail = lines.pop();
        lines.forEach(read);
        c.enqueue(value);
      } catch (e) { await finish(); c.error(e); }
    },
    async cancel() { gone.abort(); await finish(); },
  });
  return new Response(out, { headers: { "content-type": "text/event-stream", "cache-control": "no-store" } });
}

async function pronunciation(req, env) {
  if (!env.AZURE_SPEECH_KEY) return fail("not_ready", "AZURE_SPEECH_KEY");
  const pa = req.headers.get("pronunciation-assessment") ?? "";
  if (!pa || pa.length > 8000 || Number(req.headers.get("content-length") ?? 0) > MAX_WAV) return fail("bad_request");
  const wav = await req.arrayBuffer();
  if (wav.byteLength <= 44 || wav.byteLength > MAX_WAV) return fail("bad_request");
  const secs = (wav.byteLength - 44) / 32000;
  const L = ledger(env), r = await L.reserve(await tokenHash(req), 0, secs);
  if (r.error) return fail(r.error);
  const base = env.AZURE_BASE ?? `https://${env.AZURE_REGION}.stt.speech.microsoft.com`;
  let up;
  try {
    up = await fetch(base + "/speech/recognition/conversation/cognitiveservices/v1?language=ja-JP&format=detailed", {
      method: "POST", body: wav,
      headers: { "ocp-apim-subscription-key": env.AZURE_SPEECH_KEY, "content-type": "audio/wav; codecs=audio/pcm; samplerate=16000",
                 accept: "application/json", "pronunciation-assessment": pa },
    });
  } catch { await L.settle(r, 0, -secs); return fail("upstream", "network"); }
  if (up.status !== 200) {
    await L.settle(r, 0, -secs);
    console.log("azure", up.status);
    return fail(up.status === 401 ? "upstream_key" : "upstream", "HTTP " + up.status);
  }
  return new Response(up.body, { headers: { "content-type": "application/json", "cache-control": "no-store" } });
}

let checked = { at: 0, result: null };
/** Do Claude and Azure accept the keys? Both calls are free (a model list, a token). Asked at most once a minute. */
async function keysWork(env) {
  if (Date.now() - checked.at > 60e3) {
    const status = async (url, o) => { try { return (await fetch(url, o)).status; } catch { return 0; } };
    const [claude, azure] = await Promise.all([
      env.ANTHROPIC_KEY ? status((env.ANTHROPIC_BASE ?? "https://api.anthropic.com") + "/v1/models?limit=1", { headers: { "x-api-key": env.ANTHROPIC_KEY, "anthropic-version": "2026-10-21" } }) : "missing",
      env.AZURE_SPEECH_KEY ? status((env.AZURE_BASE ?? `https://${env.AZURE_REGION}.api.cognitive.microsoft.com`) + "/sts/v1.0/issueToken", { method: "POST", body: "", headers: { "ocp-apim-subscription-key": env.AZURE_SPEECH_KEY } }) : "missing",
    ]);
    checked = { at: Date.now(), result: { claude, azure } };
  }
  return checked.result;
}

export default {
  async fetch(req, env, ctx) {
    const path = new URL(req.url).pathname, at = req.method + " " + path;
    // only says whether the two keys are there, never what they are
    if (at === "GET /health") return json({ ok: true, claude: !!env.ANTHROPIC_KEY, azure: !!env.AZURE_SPEECH_KEY });
    if (at === "GET /health/keys") return json(await keysWork(env));
    if (!env.DEV_TOKEN && !env.ALLOWED_COUNTRIES.split(",").map((s) => s.trim()).includes(req.cf?.country ?? "")) return fail("region");
    try {
      switch (at) {
        case "GET /v1/challenge": return json({ challenge: await newChallenge(env) });
        case "POST /v1/attest": return await attest(req, env);
        case "POST /v1/session": return await session(req, env);
        case "POST /v1/messages": return await messages(req, env, ctx);
        case "POST /v1/pronunciation": return await pronunciation(req, env);
        case "GET /v1/usage": { const u = await ledger(env).usage(await tokenHash(req)); return u.error ? fail(u.error) : json(u); }
        default: return fail("not_found");
      }
    } catch (e) {
      if (e instanceof SyntaxError) return fail("bad_request");
      console.error(at, e?.stack ?? String(e));
      return fail("server", "server");
    }
  },
};
