// Apple App Attest checks, following
// https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server

const ROOT = `MIICITCCAaegAwIBAgIQC/O+DvHN0uD7jG5yH2IXmDAKBggqhkjOPQQDAzBSMSYw
JAYDVQQDDB1BcHBsZSBBcHAgQXR0ZXN0YXRpb24gUm9vdCBDQTETMBEGA1UECgwK
QXBwbGUgSW5jLjETMBEGA1UECAwKQ2FsaWZvcm5pYTAeFw0yMDAzMTgxODMyNTNa
Fw00NTAzMTUwMDAwMDBaMFIxJjAkBgNVBAMMHUFwcGxlIEFwcCBBdHRlc3RhdGlv
biBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJbmMuMRMwEQYDVQQIDApDYWxpZm9y
bmlhMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAERTHhmLW07ATaFQIEVwTtT4dyctdh
NbJhFs/Ii2FdCgAHGbpphY3+d8qjuDngIN3WVhQUBHAoMeQ/cLiP1sOUtgjqK9au
Yen1mMEvRq9Sk3Jm5X8U62H+xTD3FE9TgS41o0IwQDAPBgNVHRMBAf8EBTADAQH/
MB0GA1UdDgQWBBSskRBTM72+aEH/pwyp5frq5eWKoTAOBgNVHQ8BAf8EBAMCAQYw
CgYIKoZIzj0EAwMDaAAwZQIwQgFGnByvsiVbpTKwSga0kP0e8EeDS4+sQmTvb7vn
53O5+FRXgeLhpJ06ysC5PrOyAjEAp5U4xDgEgllF7En3VcE3iexZZtKeYnpqtijV
oyFraWVIyd/dganmrduC1bmTBGwD`; // Apple App Attestation Root CA, SHA-256 1C:B9:82:3B:…:42:C9:32

export const b64 = (u8) => btoa(String.fromCharCode(...u8));
export const unb64 = (s) => Uint8Array.from(atob(s.replace(/\s/g, "")), (c) => c.charCodeAt(0));
export const utf8 = (s) => new TextEncoder().encode(s);
export const sha256 = async (u8) => new Uint8Array(await crypto.subtle.digest("SHA-256", u8));
export const concat = (a, b) => { const o = new Uint8Array(a.length + b.length); o.set(a); o.set(b, a.length); return o; };
export const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
const need = (ok, why) => { if (!ok) throw new Error("attest: " + why); };

// ---- CBOR (only what App Attest uses)
export function cbor(u8) {
  let p = 0;
  const v = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
  const len = (a) => {
    if (a < 24) return a;
    let n;
    if (a === 24) { n = v.getUint8(p); p += 1; }
    else if (a === 25) { n = v.getUint16(p); p += 2; }
    else if (a === 26) { n = v.getUint32(p); p += 4; }
    else need(false, "cbor length");
    return n;
  };
  const item = (depth) => {
    need(depth < 8, "cbor depth");
    const b = v.getUint8(p++), t = b >> 5, a = b & 31;
    if (t === 7) { need(a >= 20 && a <= 22, "cbor simple"); return a === 21 ? true : a === 20 ? false : null; }
    const n = len(a);
    if (t === 0) return n;
    if (t === 1) return -1 - n;
    if (t === 2 || t === 3) {
      need(p + n <= u8.length, "cbor end");
      const s = u8.slice(p, p + n); p += n;
      return t === 2 ? s : new TextDecoder().decode(s);
    }
    if (t === 4) { const o = []; for (let i = 0; i < n; i++) o.push(item(depth + 1)); return o; }
    if (t === 5) { const o = new Map(); for (let i = 0; i < n; i++) { const k = item(depth + 1); o.set(k, item(depth + 1)); } return o; }
    need(false, "cbor type");
  };
  const value = item(0);
  return { value, end: p };
}

// ---- DER / X.509
function der(u8, at = 0) {
  const tag = u8[at];
  let l = u8[at + 1], h = 2;
  if (l & 0x80) { const n = l & 0x7f; need(n >= 1 && n <= 3, "der length"); l = 0; for (let i = 0; i < n; i++) l = l * 256 + u8[at + 2 + i]; h += n; }
  const start = at + h, end = start + l;
  need(end <= u8.length, "der end");
  return { tag, start, end, body: u8.subarray(start, end), raw: u8.subarray(at, end) };
}
function kids(node) { const o = []; let p = 0; while (p < node.body.length) { const k = der(node.body, p); o.push(k); p = k.end; } return o; }
const hex = (u8) => [...u8].map((x) => x.toString(16).padStart(2, "0")).join("");
const OID = { sha256: "2a8648ce3d040302", sha384: "2a8648ce3d040303", p256: "2a8648ce3d030107", p384: "2b81040022", nonce: "2a864886f763640802" };

function time(n) {
  let s = new TextDecoder().decode(n.body);
  if (n.tag === 0x17) s = (Number(s.slice(0, 2)) < 50 ? "20" : "19") + s;
  return Date.UTC(+s.slice(0, 4), +s.slice(4, 6) - 1, +s.slice(6, 8), +s.slice(8, 10), +s.slice(10, 12), +s.slice(12, 14));
}

function x509(bytes) {
  const [tbs, alg, sig] = kids(der(bytes));
  const f = kids(tbs);
  if (f[0].tag === 0xa0) f.shift(); // version
  const [, , issuer, validity, subject, spki] = f; // serial, sigAlg, …
  const [nb, na] = kids(validity).map(time);
  const [kalg, kbits] = kids(spki);
  const curve = hex(kids(kalg)[1].body);
  need(curve === OID.p256 || curve === OID.p384, "curve");
  const ext = new Map();
  const x = f.find((n) => n.tag === 0xa3);
  if (x) for (const e of kids(kids(x)[0])) { const p = kids(e); ext.set(hex(p[0].body), p[p.length - 1].body); }
  return { tbs: tbs.raw, sigAlg: hex(kids(alg)[0].body), sig: sig.body.subarray(1), issuer: hex(issuer.raw), subject: hex(subject.raw),
           nb, na, curve: curve === OID.p256 ? "P-256" : "P-384", point: kbits.body.slice(1), ext };
}

function rawSig(d, size) {
  const out = new Uint8Array(size * 2);
  kids(der(d)).forEach((n, i) => {
    let b = n.body; while (b.length > size && b[0] === 0) b = b.subarray(1);
    need(i < 2 && b.length <= size, "signature");
    out.set(b, size * (i + 1) - b.length);
  });
  return out;
}
async function ecVerify(point, curve, hash, sig, data) {
  const key = await crypto.subtle.importKey("raw", point, { name: "ECDSA", namedCurve: curve }, false, ["verify"]);
  return crypto.subtle.verify({ name: "ECDSA", hash }, key, rawSig(sig, curve === "P-256" ? 32 : 48), data);
}
async function signedBy(cert, parent, now) {
  need(cert.issuer === parent.subject, "issuer");
  need(now >= cert.nb && now <= cert.na, "certificate date");
  const hash = cert.sigAlg === OID.sha256 ? "SHA-256" : cert.sigAlg === OID.sha384 ? "SHA-384" : null;
  need(hash && (await ecVerify(parent.point, parent.curve, hash, cert.sig, cert.tbs)), "certificate signature");
}

const PROD = concat(utf8("appattest"), new Uint8Array(7)), DEV = utf8("appattestdevelop");

/** `categories`: 2 = TestFlight, 4 = App Store. Older iOS versions leave the value out. */
function checkCategory(ext, names, categories) {
  if (!(ext instanceof Map)) return;
  for (const n of names) if (ext.has(n)) {
    const v = ext.get(n); // Apple sends a little-endian UInt32 as bytes
    const c = v instanceof Uint8Array ? v.reduceRight((a, b) => a * 256 + b, 0) : Number(v);
    need(categories.includes(c), "validation category " + c);
  }
}

/** Returns the phone's public key (base64, uncompressed point) when Apple vouches for it. */
export async function verifyAttestation({ keyId, attestation, clientData, clientDataHash, appId, dev = false, categories = [2, 4], now = Date.now(), root = ROOT }) {
  const o = cbor(attestation).value;
  need(o instanceof Map && o.get("fmt") === "apple-appattest", "format");
  const st = o.get("attStmt"), auth = o.get("authData"), x5c = st?.get?.("x5c");
  need(Array.isArray(x5c) && x5c.length === 2 && auth instanceof Uint8Array, "shape");
  const [leaf, mid] = x5c.map(x509), top = x509(unb64(root));
  await signedBy(mid, top, now);
  await signedBy(leaf, mid, now);

  const nonce = await sha256(concat(auth, clientDataHash ?? (await sha256(clientData))));
  const e = leaf.ext.get(OID.nonce);
  need(e, "nonce extension");
  // SEQUENCE { [1] { OCTET STRING } }
  let n = kids(der(e))[0];
  while (n.tag !== 0x04) n = kids(n)[0];
  need(same(n.body, nonce), "nonce");

  need(leaf.curve === "P-256", "key type");
  const id = unb64(keyId);
  need(same(await sha256(leaf.point), id), "key id");
  need(same(auth.subarray(0, 32), await sha256(utf8(appId))), "app id");
  const v = new DataView(auth.buffer, auth.byteOffset, auth.byteLength);
  need(v.getUint32(33) === 0, "counter");
  const guid = auth.subarray(37, 53);
  need(same(guid, PROD) || (dev && same(guid, DEV)), "environment");
  const l = v.getUint16(53);
  need(same(auth.subarray(55, 55 + l), id), "credential id");
  const rest = auth.slice(55 + l), cose = cbor(rest);
  if (cose.end < rest.length) checkCategory(cbor(rest.slice(cose.end)).value, ["apple_validation_category_01"], categories);
  return b64(leaf.point);
}

/** Returns the new counter. */
export async function verifyAssertion({ assertion, clientData, publicKey, appId, counter, categories = [2, 4] }) {
  const o = cbor(assertion).value;
  const sig = o.get?.("signature"), auth = o.get?.("authenticatorData");
  need(sig instanceof Uint8Array && auth instanceof Uint8Array && auth.length >= 37, "assertion shape");
  const nonce = await sha256(concat(auth, await sha256(clientData)));
  need(await ecVerify(unb64(publicKey), "P-256", "SHA-256", sig, nonce), "assertion signature");
  need(same(auth.subarray(0, 32), await sha256(utf8(appId))), "app id");
  const c = new DataView(auth.buffer, auth.byteOffset, auth.byteLength).getUint32(33);
  need(c > counter, "counter");
  if (auth.length > 37) checkCategory(cbor(auth.slice(37)).value, ["validationCategory", "apple_validation_category_01"], categories);
  return c;
}
