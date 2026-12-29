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
        case .cn: return Strs.script(cn.isEmpty ? hk : cn)   // empty: the same as Hong Kong's
        }
    }
    static let taiwan = [("着", "著"), ("裏", "裡"), ("甚麼", "什麼"), ("麪", "麵"), ("衞", "衛"), ("牀", "床"), ("綫", "線")]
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
    var phrase: Bool { senses.first?.pos.contains("exp") == true }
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

/// an example sentence from Tatoeba (build 72); ja has its [readings]
struct DictExample: Identifiable, Hashable {
    let id: Int
    /// zh: traditional; tw and cn only where Taiwan or the mainland uses other words
    let ja, yue, zh, tw, cn, en, by: String
    /// the Chinese was made by AI, not by Tatoeba's volunteers (build 74)
    let ai: Bool
    /// what it means in the user's language
    var meaning: String {
        switch Me.choice {
        case .en: return en.isEmpty ? Strs.script(zh.isEmpty ? yue : zh) : en
        case .hk: return [yue, zh, en].first { !$0.isEmpty } ?? ""
        case .tw: return !tw.isEmpty ? tw : !zh.isEmpty ? DictSense.taiwan.reduce(zh) { $0.replacingOccurrences(of: $1.0, with: $1.1) } : en.isEmpty ? yue : en
        case .cn: return Strs.script([cn, zh, en, yue].first { !$0.isEmpty } ?? "")
        }
    }
    var showsAI: Bool { ai && Me.choice != .en }
}

/// a kanji with its readings and strokes (build 73)
struct DictKanji: Identifiable, Hashable {
    let c, on, kun: String
    let strokes, grade: Int
    let en: String
    /// one SVG path per stroke, in writing order, on a 109 × 109 square; empty: no drawing
    let paths: [String]
    var id: String { c }
}

/// Tokyo pitch accent: which morae of a reading are high (build 73)
struct Pitch: Hashable {
    let morae: [String]
    /// 0: never drops; n: drops after the nth mora
    let drop: Int
    init(_ kana: String, _ drop: Int) {
        var m: [String] = []
        for c in kana { if "ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ".contains(c), !m.isEmpty { m[m.count - 1].append(c) } else { m.append(String(c)) } }
        morae = m
        self.drop = drop
    }
    func high(_ i: Int) -> Bool { drop == 1 ? i == 0 : i > 0 && (drop == 0 || i < drop) }
}

actor DictDB {
    static let shared = DictDB(Bundle.main.url(forResource: "dict", withExtension: "sqlite"), examples: Bundle.main.url(forResource: "examples", withExtension: "sqlite"),
                               kanji: Bundle.main.url(forResource: "kanji", withExtension: "sqlite"))
    private var db: OpaquePointer?

    init(_ url: URL?, examples: URL? = nil, kanji: URL? = nil) {
        if let url { sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) }
        for (u, name) in [(examples, "x"), (kanji, "k")] {
            guard let u else { continue }
            var st: OpaquePointer?
            sqlite3_prepare_v2(db, "ATTACH DATABASE ? AS \(name)", -1, &st, nil)
            sqlite3_bind_text(st, 1, u.path, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_step(st)
            sqlite3_finalize(st)
        }
    }

    func kanji(in word: String) -> [DictKanji] {
        var seen = Set<Character>()
        return word.filter { Furigana.isKanji($0) && seen.insert($0).inserted }.flatMap { c in
            rows("SELECT c, ony, kun, strokes, grade, en, paths FROM k.kanji WHERE c=?", [String(c)]) {
                DictKanji(c: Self.str($0, 0), on: Self.str($0, 1), kun: Self.str($0, 2), strokes: Int(sqlite3_column_int64($0, 3)), grade: Int(sqlite3_column_int64($0, 4)),
                          en: Self.str($0, 5), paths: Self.list(Self.str($0, 6)))
            }
        }
    }
    private static func list(_ s: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: "\n") }

    /// the accents of the word's main reading, the usual one first
    func pitch(_ e: DictEntry) -> [Pitch] {
        rows("SELECT a FROM k.accent WHERE entry=? AND r=?", [e.id, e.reading]) { Self.str($0, 0) }
            .flatMap { $0.components(separatedBy: ",").compactMap(Int.init) }.map { Pitch(e.reading, $0) }
            .filter { $0.drop <= $0.morae.count }
    }

    func examples(_ entry: Int) -> [DictExample] {
        rows("SELECT e.id, e.ja, e.yue, e.zh, e.tw, e.cn, e.en, e.by, e.ai FROM x.word w JOIN x.ex e ON e.id=w.ex WHERE w.entry=? ORDER BY w.n", [entry]) {
            DictExample(id: Int(sqlite3_column_int64($0, 0)), ja: Self.str($0, 1), yue: Self.str($0, 2), zh: Self.str($0, 3),
                        tw: Self.str($0, 4), cn: Self.str($0, 5), en: Self.str($0, 6), by: Self.str($0, 7), ai: sqlite3_column_int64($0, 8) == 1)
        }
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

    func entries(_ ids: [Int]) -> [DictEntry] {
        ids.compactMap { rows("SELECT id, score, body FROM entry WHERE id=?", [$0], Self.entry).first }
    }

    // MARK: the word at a place in a sentence (build 71: tap a word to look it up)

    /// the word itself and what it may be a form of, the likeliest first. reading: its kana in this sentence, if known
    private func forms(of w: String, reading: String?) -> [DictEntry] {
        func find(_ t: String) -> [(DictEntry, Bool)] {
            var seen = Set<Int>(), out: [(DictEntry, Bool)] = []
            for e in exact(t) where seen.insert(e.id).inserted { out.append((e, true)) }
            for (base, kind) in Deinflect.bases(t).flatMap({ $0 }) {
                for e in exact(base) where e.senses.contains(where: { $0.pos.contains { Deinflect.fits($0, kind) } }) && seen.insert(e.id).inserted { out.append((e, false)) }
            }
            return out
        }
        let t = Self.norm(w), isKana = !w.contains(where: Furigana.isKanji)
        let read = reading.map { Set(find(Self.norm($0)).map(\.0.id)) }
        func rank(_ x: (DictEntry, Bool)) -> Int {
            x.0.score + (x.1 ? 0 : isKana ? 30 : 200) + (read?.contains(x.0.id) == false ? 1000 : 0) + (isKana && !x.0.kana ? 500 : 0)
        }
        var out = find(t)
        // a reading that fits none of them is ignored for one word, see word(in:) for several
        if let read, !out.contains(where: { read.contains($0.0.id) }) { out = out.filter { _ in false } }
        return out.sorted { rank($0) < rank($1) }.map(\.0)
    }

    /// the longest word of the dictionary that covers the character at a UTF-16 offset; empty entries: a word it doesn't have
    func word(in text: String, at: Int, rb: [[String]]?) -> (surface: String, entries: [DictEntry])? {
        let ns = text as NSString
        let tk = CFStringTokenizerCreate(nil, text as CFString, CFRange(location: 0, length: ns.length), kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale)
        var tokens: [NSRange] = []
        while CFStringTokenizerAdvanceToNextToken(tk) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tk)
            let t = ns.substring(with: NSRange(location: r.location, length: r.length))
            if t.contains(where: { $0.isLetter || $0.isNumber }) { tokens.append(NSRange(location: r.location, length: r.length)) }
        }
        guard let hit = tokens.firstIndex(where: { NSLocationInRange(at, $0) }) else { return nil }
        // start after the last mark or gap before the tapped place, and take the longest word each time
        var i = hit
        while i > 0, NSMaxRange(tokens[i - 1]) == tokens[i].location { i -= 1 }
        let placed = Furigana.placed(text, rb)
        func reading(_ r: NSRange) -> String? {
            var out = "", pos = r.location
            for (a, k) in placed where NSIntersectionRange(a, r).length > 0 {
                guard a.location >= pos, NSMaxRange(a) <= NSMaxRange(r) else { return nil }
                out += ns.substring(with: NSRange(location: pos, length: a.location - pos)) + k
                pos = NSMaxRange(a)
            }
            out += ns.substring(with: NSRange(location: pos, length: NSMaxRange(r) - pos))
            return out.contains(where: Furigana.isKanji) ? nil : out
        }
        /// the longest word starting at a token: its last token, text and entries. single: leave out set phrases (雨が降る)
        func longest(_ i: Int, single: Bool) -> (Int, String, [DictEntry])? {
            var j = i
            while j + 1 < tokens.count, j - i < 7, NSMaxRange(tokens[j]) == tokens[j + 1].location, NSMaxRange(tokens[j + 1]) - tokens[i].location <= 14 { j += 1 }
            while j >= i {
                let r = NSRange(location: tokens[i].location, length: NSMaxRange(tokens[j]) - tokens[i].location)
                let w = ns.substring(with: r), k = w.contains(where: Furigana.isKanji)
                var es = forms(of: w, reading: k ? reading(r) : nil)
                if es.isEmpty, j == i, k { es = forms(of: w, reading: nil) }
                // several short kana words in a row can look like a rare one
                if j > i, !k { es = es.filter { $0.common && $0.kana } }
                if single, j > i { es = es.filter { !$0.phrase } }
                if !es.isEmpty { return (j, w, es) }
                j -= 1
            }
            return nil
        }
        while i <= hit {
            guard let (j, w, es) = longest(i, single: false) else { i += 1; continue }
            guard j >= hit else { i = j + 1; continue }
            // a tap inside a set phrase: the phrase, then the word itself
            if es[0].phrase, j > i {
                var k = i
                while k <= hit {
                    guard let (m, _, own) = longest(k, single: true) else { k += 1; continue }
                    if m >= hit { return (w, [es[0]] + own.filter { $0.id != es[0].id } + es.dropFirst().filter { e in !own.contains { $0.id == e.id } }) }
                    k = m + 1
                }
            }
            return (w, es)
        }
        return (ns.substring(with: tokens[hit]), [])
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
