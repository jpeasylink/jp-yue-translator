import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { verifyAttestation, verifyAssertion, unb64, b64, utf8, sha256, concat } from "../src/attest.js";

const S = JSON.parse(readFileSync(new URL("apple-sample.json", import.meta.url)));
// Apple's sample signed the challenge text itself, without hashing it first; the App hashes it as the guide says
const now = Date.UTC(2026, 3, 21), base = { keyId: S.keyId, attestation: unb64(S.attestation), clientDataHash: utf8(S.challenge), appId: S.appId, categories: [1], now };

test("Apple's own sample is accepted", async () => { assert.equal(unb64(await verifyAttestation(base)).length, 65); });
for (const [name, change, why] of [
  ["another challenge", { clientDataHash: utf8("x") }, /nonce/],
  ["another App", { appId: "1234567890.com.example.other" }, /app id/],
  ["another key id", { keyId: b64(new Uint8Array(32)) }, /key id/],
  ["expired certificate", { now: Date.UTC(2026, 5, 1) }, /certificate date/],
  ["wrong kind of build", { categories: [2, 4] }, /validation category 1/],
]) test("refused: " + name, () => assert.rejects(verifyAttestation({ ...base, ...change }), why));

test("refused: a changed certificate or auth data, any byte", async () => {
  const raw = unb64(S.attestation);
  let ok = 0;
  // the receipt in the middle is not part of what is verified, so only the certificates and authData count
  const text = Buffer.from(raw).toString("latin1"), receipt = text.indexOf("receipt"), auth = text.indexOf("authData");
  for (let i = 60; i < raw.length; i += 13) {
    if (i > receipt - 2 && i < auth + 8) continue;
    const a = raw.slice(); a[i] ^= 1;
    try { await verifyAttestation({ ...base, attestation: a }); ok++; } catch {}
  }
  assert.equal(ok, 0);
});

const head = (major, n) => n < 24 ? [major << 5 | n] : n < 256 ? [major << 5 | 24, n] : [major << 5 | 25, n >> 8, n & 255];
const bytes = (u) => [...head(2, u.length), ...u], str = (s) => [...head(3, s.length), ...utf8(s)];
const derInt = (u) => { let b = [...u]; while (b.length > 1 && !b[0] && b[1] < 128) b.shift(); if (b[0] > 127) b.unshift(0); return [2, b.length, ...b]; };
export async function makeAssertion(priv, appId, counter, clientData) {
  const auth = concat(await sha256(utf8(appId)), new Uint8Array([0x40, counter >>> 24, counter >> 16 & 255, counter >> 8 & 255, counter & 255]));
  const nonce = await sha256(concat(auth, await sha256(clientData)));
  const raw = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, priv, nonce));
  const rs = [...derInt(raw.slice(0, 32)), ...derInt(raw.slice(32))];
  return new Uint8Array([0xa2, ...str("signature"), ...bytes([0x30, rs.length, ...rs]), ...str("authenticatorData"), ...bytes(auth)]);
}
test("assertions", async () => {
  const k = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const pub = b64(new Uint8Array(await crypto.subtle.exportKey("raw", k.publicKey))), cd = utf8("challenge");
  for (let i = 1; i < 30; i++) { // many signatures, so short r/s values come up too
    const a = await makeAssertion(k.privateKey, "T.app", i, cd);
    assert.equal(await verifyAssertion({ assertion: a, clientData: cd, publicKey: pub, appId: "T.app", counter: i - 1 }), i);
  }
  const a = await makeAssertion(k.privateKey, "T.app", 5, cd), good = { assertion: a, clientData: cd, publicKey: pub, appId: "T.app", counter: 4 };
  await assert.rejects(verifyAssertion({ ...good, counter: 5 }), /counter/);
  await assert.rejects(verifyAssertion({ ...good, clientData: utf8("other") }), /signature/);
  await assert.rejects(verifyAssertion({ ...good, appId: "T.other" }), /app id/);
});
