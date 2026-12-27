import { DurableObject } from "cloudflare:workers";

// One object for the whole App: registered phones, sessions and the daily spending. Being a single object, the
// "is there budget left?" check and the charge happen together, so many calls at once cannot slip past the limit.
const HOUR = 3600e3;

export class Ledger extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS device (id TEXT PRIMARY KEY, pub TEXT NOT NULL, counter INTEGER NOT NULL, made INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS session (hash TEXT PRIMARY KEY, device TEXT NOT NULL, until INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS usage (day TEXT NOT NULL, device TEXT NOT NULL, hkd REAL NOT NULL DEFAULT 0, audio REAL NOT NULL DEFAULT 0,
        calls INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, device));
      CREATE TABLE IF NOT EXISTS secret (k TEXT PRIMARY KEY, v TEXT NOT NULL);`);
    this.recent = new Map(); // device -> times of its latest calls
  }

  num(k) { const n = Number(this.env[k]); if (!Number.isFinite(n)) throw new Error("bad setting " + k); return n; }
  day(t = Date.now()) { return new Date(t + this.num("DAY_UTC_OFFSET_HOURS") * HOUR).toISOString().slice(0, 10); }
  row(day, device) {
    return this.sql.exec("SELECT hkd, audio, calls FROM usage WHERE day = ? AND device = ?", day, device).toArray()[0] ?? { hkd: 0, audio: 0, calls: 0 };
  }
  add(day, device, hkd, audio, calls) {
    this.sql.exec(`INSERT INTO usage (day, device, hkd, audio, calls) VALUES (?, ?, MAX(0, ?), ?, ?)
      ON CONFLICT (day, device) DO UPDATE SET hkd = MAX(0, hkd + ?), audio = audio + ?, calls = calls + ?`,
      day, device, hkd, audio, calls, hkd, audio, calls);
  }

  /** key that signs the one-time challenges; made here once, never leaves Cloudflare */
  challengeKey() {
    const r = this.sql.exec("SELECT v FROM secret WHERE k = 'challenge'").toArray()[0];
    if (r) return r.v;
    const v = [...crypto.getRandomValues(new Uint8Array(32))].map((x) => x.toString(16).padStart(2, "0")).join("");
    this.sql.exec("INSERT INTO secret (k, v) VALUES ('challenge', ?)", v);
    return v;
  }

  device(id) { return this.sql.exec("SELECT pub, counter FROM device WHERE id = ?", id).toArray()[0] ?? null; }

  register(id, pub) {
    if (this.device(id)) return "known"; // a new session needs an assertion, not the same attestation again
    const n = this.sql.exec("SELECT COUNT(*) AS n FROM device WHERE made > ?", Date.now() - 24 * HOUR).one().n;
    if (n >= this.num("NEW_DEVICES_PER_DAY")) return "full";
    this.sql.exec("INSERT INTO device (id, pub, counter, made) VALUES (?, ?, 0, ?)", id, pub, Date.now());
    return "ok";
  }

  /** false when another request already used this counter */
  bump(id, counter) {
    return this.sql.exec("UPDATE device SET counter = ? WHERE id = ? AND counter < ? RETURNING id", counter, id, counter).toArray().length === 1;
  }

  openSession(hash, device, ms) {
    const now = Date.now();
    this.sql.exec("DELETE FROM session WHERE until < ?", now);
    this.sql.exec("DELETE FROM usage WHERE day < ?", this.day(now - 90 * 24 * HOUR));
    this.sql.exec("INSERT INTO session (hash, device, until) VALUES (?, ?, ?)", hash, device, now + ms);
  }

  who(hash) {
    return this.sql.exec("SELECT device FROM session WHERE hash = ? AND until > ?", hash, Date.now()).toArray()[0]?.device ?? null;
  }

  /** Checks the session and the limits, and charges the estimate. { error } or { day, device } */
  reserve(hash, hkd, audio) {
    const device = this.who(hash);
    if (!device) return { error: "session" };
    const now = Date.now(), times = (this.recent.get(device) ?? []).filter((t) => t > now - 60e3);
    if (times.length >= this.num("DEVICE_CALLS_PER_MIN")) return { error: "too_fast" };
    const day = this.day(now), mine = this.row(day, device), all = this.row(day, "*");
    if (audio > 0) {
      if (mine.audio + audio > this.num("DEVICE_PRON_MIN_PER_DAY") * 60) return { error: "device_audio" };
      if (all.audio + audio > this.num("TOTAL_PRON_MIN_PER_DAY") * 60) return { error: "total_audio" };
    } else {
      if (mine.hkd + hkd > this.num("DEVICE_HKD_PER_DAY")) return { error: "device_budget" };
      if (all.hkd + hkd > this.num("TOTAL_HKD_PER_DAY")) return { error: "total_budget" };
    }
    times.push(now);
    this.recent.set(device, times);
    this.add(day, device, hkd, audio, 1);
    this.add(day, "*", hkd, audio, 1);
    return { day, device };
  }

  /** the difference between the real cost and the estimate */
  settle(r, hkd, audio = 0) {
    this.add(r.day, r.device, hkd, audio, 0);
    this.add(r.day, "*", hkd, audio, 0);
  }

  usage(hash) {
    const device = this.who(hash);
    if (!device) return { error: "session" };
    const day = this.day(), m = this.row(day, device), short = device.slice(0, 8);
    const out = { day, device: short, hkd: m.hkd, hkdLimit: this.num("DEVICE_HKD_PER_DAY"), pronMin: m.audio / 60, pronMinLimit: this.num("DEVICE_PRON_MIN_PER_DAY") };
    if ((this.env.OWNER_DEVICES ?? "").split(",").map((s) => s.trim()).includes(short)) {
      const t = this.row(day, "*");
      const month = this.sql.exec("SELECT COALESCE(SUM(hkd), 0) AS h FROM usage WHERE device = '*' AND day LIKE ?", day.slice(0, 7) + "%").one().h;
      out.total = { hkd: t.hkd, hkdLimit: this.num("TOTAL_HKD_PER_DAY"), pronMin: t.audio / 60, calls: t.calls, monthHkd: month };
    }
    return out;
  }
}
