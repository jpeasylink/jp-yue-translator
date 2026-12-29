import Foundation
import SQLite3

// MARK: 字典 (build 70): JMdict on the phone, no AI and no network when looking a word up.
// dict.sqlite is built by ios/tools/build_dict.py; the Chinese meanings in it were translated once beforehand.

struct DictSense: Hashable {
    let pos: [String], tags: [String]
    let info: String, only: String, en: String
    /// Chinese for Hong Kong / Taiwan / the mainland (the last two empty when the same as Hong Kong's)
    let hk: String, tw: String, cn: String

    /// the meaning in the user's language; nil: not translated, show the English
    var zh: String? {
        if hk.isEmpty { return nil }
        switch Me.choice {
        case .en: return nil
        case .hk: return hk
        // Hong Kong's wording in the characters Taiwan uses
        case .tw: return tw.isEmpty ? Self.taiwan.reduce(hk) { $0.replacingOccurrences(of: $1.0, with: $1.1) } : tw
        case .cn: return Strs.script(cn.isEmpty ? (tw.isEmpty ? hk : tw) : cn)
        }
    }
    private static let taiwan = [("着", "著"), ("裏", "裡"), ("甚麼", "什麼"), ("麪", "麵"), ("衞", "衛"), ("牀", "床"), ("綫", "線")]
    var text: String { zh ?? en }
}

struct DictEntry: Identifiable, Hashable {
    let id: Int
    let score: Int
    let words: [String], readings: [String]
    let senses: [DictSense]
    var word: String { words.first ?? readings.first ?? "" }
    var reading: String { readings.first ?? "" }
    /// usually written in kana (其れ → それ)
    var kana: Bool { words.isEmpty || senses.first?.tags.contains("uk") == true }
    var title: String { kana ? reading : word }
    var common: Bool { score < 100 }

    init?(id: Int, score: Int, body: String) {
        let lines = body.components(separatedBy: "\n")
        let head = lines[0].components(separatedBy: "\u{1f}")
        guard head.count == 2 else { return nil }
        self.id = id
        self.score = score
        words = Self.list(head[0], "\u{1e}")
        readings = Self.list(head[1], "\u{1e}")
        senses = lines.dropFirst().compactMap {
            let f = $0.components(separatedBy: "\u{1f}")
            guard f.count == 8 else { return nil }
            return DictSense(pos: Self.list(f[0], " "), tags: Self.list(f[1], " "), info: f[2], only: f[3], en: f[4], hk: f[5], tw: f[6], cn: f[7])
        }
    }
    private static func list(_ s: String, _ sep: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: sep) }
}

struct DictResult {
    /// the word itself (or what a conjugated form comes from), then longer words that start with it
    var words: [DictEntry] = []
    /// words whose meaning is what was typed
    var meanings: [DictEntry] = []
    var isEmpty: Bool { words.isEmpty && meanings.isEmpty }
}

actor DictDB {
    static let shared = DictDB(Bundle.main.url(forResource: "dict", withExtension: "sqlite"))
    private var db: OpaquePointer?

    init(_ url: URL?) {
        if let url { sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) }
    }

    private func rows<T>(_ sql: String, _ args: [Any], _ read: (OpaquePointer) -> T?) -> [T] {
        var st: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return [] }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() {
            if let n = a as? Int { sqlite3_bind_int64(st, Int32(i + 1), Int64(n)) }
            else if let s = a as? String { sqlite3_bind_text(st, Int32(i + 1), s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        }
        var out: [T] = []
        while sqlite3_step(st) == SQLITE_ROW { if let r = read(st) { out.append(r) } }
        return out
    }
    private static func str(_ st: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }
    private static func entry(_ st: OpaquePointer) -> DictEntry? {
        DictEntry(id: Int(sqlite3_column_int64(st, 0)), score: Int(sqlite3_column_int64(st, 1)), body: str(st, 2))
    }

    func info(_ key: String) -> String { rows("SELECT v FROM meta WHERE k=?", [key]) { Self.str($0, 0) }.first ?? "" }

    private func exact(_ t: String) -> [DictEntry] {
        rows("SELECT e.id, e.score, e.body FROM form f JOIN entry e ON e.id=f.id WHERE f.t=? ORDER BY e.score LIMIT 30", [t], Self.entry)
    }
    private func starting(_ t: String) -> [DictEntry] {
        rows("SELECT e.id, e.score, e.body FROM form f JOIN entry e ON e.id=f.id WHERE f.t>? AND f.t<? GROUP BY e.id ORDER BY e.score + 6*min(length(f.t)) LIMIT 40",
             [t, t + "\u{10FFFF}"], Self.entry)
    }
    private func meaning(_ t: String) -> [DictEntry] {
        rows("SELECT e.id, e.score, e.body FROM gloss g JOIN entry e ON e.id=g.id WHERE g.t=? ORDER BY min(g.n, 6)*10 + e.score LIMIT 30", [t], Self.entry)
            + rows("SELECT e.id, e.score, e.body FROM gloss g JOIN entry e ON e.id=g.id WHERE g.t>? AND g.t<? GROUP BY e.id ORDER BY min(g.n)*10 + e.score + 6*min(length(g.t)) LIMIT 20",
                   [t, t + "\u{10FFFF}"], Self.entry)
    }

    func search(_ typed: String) -> DictResult {
        let q = Self.norm(typed)
        guard !q.isEmpty else { return DictResult() }
        var out = DictResult()
        var seen = Set<Int>()
        func add(_ es: [DictEntry]) { for e in es where seen.insert(e.id).inserted { out.words.append(e) } }
        // typed in Latin letters: a reading (taberu) or an English word (eat)
        let latin = q.unicodeScalars.allSatisfy { $0.isASCII }
        let forms = latin ? [q, Self.kana(q)].compactMap { $0 } : [q]
        for t in forms { add(exact(t)) }
        for t in forms where t != q || !latin {
            for step in Deinflect.bases(t) {
                add(step.flatMap { base, kind in exact(base).filter { e in e.senses.contains { $0.pos.contains { Deinflect.fits($0, kind) } } } }
                    .sorted { $0.score < $1.score })
            }
        }
        for t in forms { add(starting(t)) }
        var m = Set<Int>()
        let plain = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Chinese typed in simplified characters is looked up in traditional ones too
        let hant = plain.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? plain
        for t in plain == hant ? [plain] : [hant, plain] { for e in meaning(t) where m.insert(e.id).inserted { out.meanings.append(e) } }
        return out
    }

    /// the same as norm() in build_dict.py
    static func norm(_ s: String) -> String {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "・", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "　", with: "")
        return String(String.UnicodeScalarView(s.unicodeScalars.map { ("ァ"..."ヶ").contains($0) ? Unicode.Scalar($0.value - 0x60)! : $0 }))
    }

    /// romaji → hiragana; nil when it isn't romaji
    static func kana(_ s: String) -> String? {
        guard let k = s.applyingTransform(.latinToHiragana, reverse: false),
              k.unicodeScalars.allSatisfy({ (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC }) else { return nil }
        return k
    }
}

/// 食べました → 食べる, 高くなかった → 高い: the dictionary form of a conjugated word
enum Deinflect {
    /// kinds: v1, v5, adj-i, vs (勉強する → 勉強), vs-i (する), vk (来る)
    static func fits(_ pos: String, _ kind: String) -> Bool {
        switch kind {
        case "vs": return pos == "vs"
        case "vs-i": return pos.hasPrefix("vs-")
        case "adj-i": return pos == "adj-i" || pos == "adj-ix"
        default: return pos.hasPrefix(kind)
        }
    }
    /// ending, what it becomes, kind of the ending ("" = nothing more follows it), kind of the result
    typealias Rule = (from: String, to: String, inn: String, out: String)

    static let rules: [Rule] = {
        var r: [Rule] = []
        // after the ます stem / ない stem / て form: (ending, how the ending itself conjugates)
        let masu = [("ます", ""), ("ました", ""), ("ません", ""), ("ませんでした", ""), ("ましょう", ""), ("まして", ""), ("たい", "adj-i"), ("ながら", ""),
                    ("なさい", ""), ("そう", ""), ("すぎる", "v1"), ("やすい", "adj-i"), ("にくい", "adj-i"), ("はじめる", "v1"), ("つづける", "v1")]
        let nai = [("ない", "adj-i"), ("ず", ""), ("ずに", "")]
        let te = [("て", ""), ("た", ""), ("たら", ""), ("たり", ""), ("ている", "v1"), ("てる", "v1"), ("ていた", ""), ("ています", ""), ("ておく", "v5"), ("てしまう", "v5"),
                  ("ちゃう", "v5"), ("てください", ""), ("てみる", "v1"), ("ても", ""), ("てある", "v5"), ("てくる", "vk"), ("ていく", "v5"), ("てくれる", "v1"), ("てもらう", "v5"), ("てあげる", "v1")]
        func voiced(_ s: String) -> String {
            s.hasPrefix("ちゃ") ? "じゃ" + s.dropFirst(2) : (s.first == "て" ? "で" : "だ") + s.dropFirst()
        }
        // う-verbs: dictionary ending, あ/い/え/お rows, sound change before て, voiced
        for (u, a, i, e, o, t, v) in [("う", "わ", "い", "え", "お", "っ", false), ("く", "か", "き", "け", "こ", "い", false), ("ぐ", "が", "ぎ", "げ", "ご", "い", true),
                                      ("す", "さ", "し", "せ", "そ", "し", false), ("つ", "た", "ち", "て", "と", "っ", false), ("ぬ", "な", "に", "ね", "の", "ん", true),
                                      ("ぶ", "ば", "び", "べ", "ぼ", "ん", true), ("む", "ま", "み", "め", "も", "ん", true), ("る", "ら", "り", "れ", "ろ", "っ", false)] {
            for (s, k) in masu { r.append((i + s, u, k, "v5")) }
            for (s, k) in nai { r.append((a + s, u, k, "v5")) }
            for (s, k) in te { r.append((t + (v ? voiced(s) : s), u, k, "v5")) }
            r += [(a + "れる", u, "v1", "v5"), (a + "せる", u, "v1", "v5"), (e + "る", u, "v1", "v5"), (e + "ば", u, "", "v5"), (e, u, "", "v5"), (o + "う", u, "", "v5")]
        }
        for w in ["行", "い"] { for (s, k) in te { r.append((w + "っ" + s, w + "く", k, "v5")) } }
        // stems of る-verbs, する and 来る
        for (stem, naiStem, to, out) in [("", "", "る", "v1"), ("し", "し", "する", "vs-i"), ("し", "し", "", "vs"), ("来", "来", "来る", "vk"), ("き", "こ", "くる", "vk")] {
            for (s, k) in masu + te { r.append((stem + s, to, k, out)) }
            for (s, k) in nai { r.append((naiStem + s, to, k, out)) }
        }
        r += [("られる", "る", "v1", "v1"), ("れる", "る", "v1", "v1"), ("させる", "る", "v1", "v1"), ("れば", "る", "", "v1"), ("ろ", "る", "", "v1"), ("よう", "る", "", "v1")]
        for (to, out) in [("する", "vs-i"), ("", "vs")] {
            r += [("される", to, "v1", out), ("させる", to, "v1", out), ("できる", to, "v1", out), ("すれば", to, "", out), ("しよう", to, "", out), ("しろ", to, "", out), ("せず", to, "", out), ("せずに", to, "", out)]
        }
        r.append(("する", "", "vs-i", "vs"))
        for (a, b) in [("来", "来る"), ("こ", "くる")] {
            r += [(a + "られる", b, "v1", "vk"), (a + "させる", b, "v1", "vk"), (a + "よう", b, "", "vk"), (a + "い", b, "", "vk")]
        }
        for (s, k) in [("く", ""), ("くて", ""), ("かった", ""), ("くない", "adj-i"), ("くなる", "v5"), ("ければ", ""), ("かったら", ""), ("さ", ""), ("そう", ""), ("すぎる", "v1")] {
            r.append((s, "い", k, "adj-i"))
        }
        return r
    }()

    /// possible dictionary forms (form, kind), grouped by how many endings were taken off
    static func bases(_ word: String) -> [[(String, String)]] {
        var out: [[(String, String)]] = [], seen = Set<String>(), now = [(word, "")]
        for _ in 0..<4 {
            var next: [(String, String)] = []
            for (w, kind) in now {
                for r in rules where w.hasSuffix(r.from) && (kind.isEmpty || r.inn == kind) {
                    let b = String(w.dropLast(r.from.count)) + r.to
                    if b.count > (r.out == "vs" ? 0 : 1), seen.insert(b + "/" + r.out).inserted { next.append((b, r.out)) }
                }
            }
            out.append(next)
            now = next
        }
        return out
    }
}
