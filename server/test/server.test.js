// The whole server in Cloudflare's local runtime, with pretend Claude and Azure servers behind it. No real key is used.
import test, { before, after } from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { unstable_dev } from "wrangler";

let up, w, store, seen = [], mode = "ok";
const cfg = fileURLToPath(new URL("../wrangler.jsonc", import.meta.url)), main = fileURLToPath(new URL("../src/index.js", import.meta.url));
const sse = (o) => `event: ${o.type}\ndata: ${JSON.stringify(o)}\n\n`;

before(async () => {
  up = http.createServer(async (q, r) => {
    const slow = mode === "slow", chunks = []; for await (const c of q) chunks.push(c);
    const body = Buffer.concat(chunks); seen.push({ url: q.url, headers: q.headers, body });
    if (q.url.startsWith("/speech")) { r.writeHead(mode === "bad" ? 403 : 200, { "content-type": "application/json" }); return r.end('{"RecognitionStatus":"Success"}'); }
    if (mode === "bad") { r.writeHead(529); return r.end('{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}'); }
    r.writeHead(200, { "content-type": "text/event-stream" });
    r.write(sse({ type: "message_start", message: { usage: { input_tokens: 1000, output_tokens: 1 } } }));
    const t = sse({ type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "こんにちは" } }), b = Buffer.from(t);
    r.write(b.subarray(0, b.length - 12)); await new Promise((k) => setTimeout(k, 60)); r.write(b.subarray(b.length - 12)); // cut inside a character
    if (slow) return; // never ends
    r.end(sse({ type: "message_delta", delta: { stop_reason: "end_turn" }, usage: { output_tokens: 500 } }) + sse({ type: "message_stop" }));
  }).listen(0, "127.0.0.1");
  await new Promise((k) => up.once("listening", k));
  const at = "http://127.0.0.1:" + up.address().port;
  store = mkdtempSync(join(tmpdir(), "jpyue-"));
  w = await unstable_dev(main, { config: cfg, persistTo: store, logLevel: "error", experimental: { disableExperimentalWarning: true },
    vars: { DEV_TOKEN: "local-test", ANTHROPIC_KEY: "fake-claude", AZURE_SPEECH_KEY: "fake-azure", ANTHROPIC_BASE: at, AZURE_BASE: at,
            DEVICE_HKD_PER_DAY: "1", TOTAL_HKD_PER_DAY: "30", DEVICE_PRON_MIN_PER_DAY: "0.1", DEVICE_CALLS_PER_MIN: "1000", OWNER_DEVICES: "dev-simu" } });
});
after(async () => { await w?.stop(); up?.closeAllConnections(); up?.close(); if (store) rmSync(store, { recursive: true, force: true }); });

let token;
const login = async () => (await (await w.fetch("/v1/session", { method: "POST", body: JSON.stringify({ dev: "local-test" }) })).json()).token;
const ask = (b = {}, t = token, o = {}) => w.fetch("/v1/messages", { method: "POST", headers: { authorization: "Bearer " + t }, body: JSON.stringify({ model: "claude-opus-5-5", effort: "high", prompt: "hello", ...b }), ...o });
const usage = async () => (await w.fetch("/v1/usage", { headers: { authorization: "Bearer " + token } })).json();
const code = async (r) => (await r.json()).error?.type;

test("health shows only yes/no", async () => assert.deepEqual(await (await w.fetch("/health")).json(), { ok: true, claude: true, azure: true }));

test("nobody gets in without a session", async () => {
  for (const t of ["", "x", "0".repeat(64)]) { const r = await ask({}, t); assert.equal(r.status, 401); assert.equal(await code(r), "session"); }
  assert.equal(await code(await w.fetch("/v1/session", { method: "POST", body: JSON.stringify({ dev: "wrong" }) })), "bad_request");
  const { challenge } = await (await w.fetch("/v1/challenge")).json();
  const p = (path, b) => w.fetch(path, { method: "POST", body: JSON.stringify(b) });
  assert.equal(await code(await p("/v1/session", { keyId: "a", assertion: "AA==", challenge })), "unknown_device");
  assert.equal(await code(await p("/v1/session", { keyId: "a", assertion: "AA==", challenge: challenge.slice(0, -1) + "x" })), "attest");
  assert.equal(await code(await p("/v1/attest", { keyId: "a", attestation: "AAAA", challenge })), "attest");
  assert.equal(await code(await w.fetch("/v1/session", { method: "POST", body: "{" })), "bad_request");
  assert.equal(seen.length, 0);
});

test("translation streams through and is charged by its real tokens", async () => {
  token = await login();
  const r = await ask();
  assert.equal(r.status, 200);
  const text = await r.text();
  assert.match(text, /こんにちは/); assert.match(text, /message_stop/);
  const s = seen.at(-1), b = JSON.parse(s.body);
  assert.equal(s.headers["x-api-key"], "fake-claude");
  assert.deepEqual([b.model, b.max_tokens, b.stream, b.output_config.effort], ["claude-opus-5-5", 16000, true, "high"]);
  const u = await usage(), want = (1000 * 4 + 500 * 20) / 1e6 * 7.84;
  assert.ok(Math.abs(u.hkd - want) < 1e-9, `${u.hkd} ${want}`);
  assert.ok(Math.abs(u.total.hkd - want) < 1e-9);
});

test("only the App's own kind of request is taken", async () => {
  const n = seen.length;
  for (const b of [{ model: "claude-fable-5-2" }, { model: "toString" }, { effort: "max" }, { prompt: "" }, { prompt: "あ".repeat(60001) }]) assert.equal(await code(await ask(b)), "bad_request");
  assert.equal(seen.length, n);
});

test("a failed call costs nothing", async () => {
  const a = await usage(); mode = "bad";
  const r = await ask(); assert.equal(r.status, 502); assert.equal((await r.json()).error.message, "Overloaded");
  mode = "ok";
  assert.ok(Math.abs((await usage()).hkd - a.hkd) < 1e-9);
});

test("hanging up keeps the estimate", async () => {
  const a = await usage(); mode = "slow";
  const c = new AbortController(), r = await ask({}, token, { signal: c.signal });
  const rd = r.body.getReader(); await rd.read(); c.abort(); await rd.cancel().catch(() => {});
  mode = "ok"; await new Promise((k) => setTimeout(k, 500));
  const b = await usage(); assert.ok(b.hkd > a.hkd + 0.2, JSON.stringify([r.status, a, b]));
});

test("daily limit holds even with many calls at once", async () => {
  const rs = await Promise.all(Array.from({ length: 25 }, () => ask()));
  const st = rs.map((r) => r.status); await Promise.all(rs.map((r) => r.text()));
  assert.ok(st.includes(200) && st.includes(429), st.join());
  assert.ok((await usage()).hkd <= 1);
  const big = await ask({ prompt: "あ".repeat(40000) }); assert.equal(await code(big), "device_budget");
});

test("pronunciation: passes the sound on, counts seconds, stops at the limit", async () => {
  const go = (secs, h = {}) => w.fetch("/v1/pronunciation", { method: "POST", headers: { authorization: "Bearer " + token, "pronunciation-assessment": "e30=", ...h }, body: new Uint8Array(44 + 32000 * secs) });
  assert.equal((await go(4)).status, 200);
  const s = seen.at(-1);
  assert.equal(s.headers["ocp-apim-subscription-key"], "fake-azure"); assert.equal(s.body.length, 44 + 128000); assert.match(s.url, /language=ja-JP/);
  assert.equal(await code(await go(4)), "device_audio");
  assert.equal(await code(await go(40)), "bad_request");
  mode = "bad"; assert.equal((await go(1)).status, 502); mode = "ok";
  assert.ok(Math.abs((await usage()).pronMin - 4 / 60) < 1e-9);
});
