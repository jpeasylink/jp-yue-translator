import Foundation

// MARK: 我嘅語言 (build 45): the user speaks 廣東話, 國語 or English; Chinese in 繁體 or 簡體

enum Me {
    /// the user's language; first run of build 45: whatever the bottom of the translate page was set to
    static var lang: Lang {
        let d = UserDefaults.standard
        if let s = d.string(forKey: K.myLang), let l = Lang(rawValue: s), l != .ja { return l }
        let old = d.string(forKey: "langBottom") ?? "yue"
        let l: Lang = old == "en" || (old == "ja" && d.string(forKey: "langTop") == "en") ? .en : .yue
        d.set(l.rawValue, forKey: K.myLang)
        return l
    }
    // build 50: one 「語言」 setting with four choices (Choice); 簡體 is always mainland Mandarin, 繁體 Mandarin is Taiwan's
    /// 簡體: Mandarin as in mainland China, UI and AI output in simplified characters
    static var hans: Bool { lang == .zh && UserDefaults.standard.string(forKey: K.script) == "hans" }
    /// Mandarin speech recognition and voice: Taiwan for 繁體, mainland for 簡體
    static var mandarinLocale: String { hans ? "zh-CN" : "zh-TW" }

    enum Choice: String, CaseIterable, Identifiable {
        case hk, tw, cn, en
        var id: String { rawValue }
        var name: String { switch self { case .hk: "繁體（香港）"; case .tw: "繁體（台灣）"; case .cn: "简体"; case .en: "English" } }
        /// what it means, in that language
        var detail: String { switch self { case .hk: "廣東話"; case .tw: "國語"; case .cn: "普通话"; case .en: "English" } }
    }
    static var choice: Choice {
        get {
            let d = UserDefaults.standard
            switch lang {
            case .en, .ja: return .en
            case .yue: return .hk
            case .zh:
                // before build 50 the accent was a setting of its own: 大陸口音 now means 簡體
                return d.string(forKey: K.script) == "hans" || d.string(forKey: K.mandarin) == "cn" ? .cn : .tw
            }
        }
        set {
            let d = UserDefaults.standard
            d.set(newValue == .hk ? "yue" : newValue == .en ? "en" : "zh", forKey: K.myLang)
            d.set(newValue == .cn ? "hans" : "hant", forKey: K.script)
            d.set(newValue == .cn ? "cn" : "tw", forKey: K.mandarin)
        }
    }
    /// build 50: settings from build 45-49 put into one of the four choices (廣東話＋簡體 becomes 繁體（香港）)
    static func migrate() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "choice50") else { return }
        choice = choice
        d.set(true, forKey: "choice50")
    }
}

/// A UI string written in Cantonese, with `\(…)` parts kept as arguments: `L("今日要溫 \(n) 張")` looks up
/// 「今日要溫 %@ 張」 in the 國語 / English table and puts n back in.
struct LText: ExpressibleByStringInterpolation {
    var key = ""
    var args: [String] = []
    init(stringLiteral s: String) { key = s }
    init(stringInterpolation i: Interp) { key = i.key; args = i.args }
    struct Interp: StringInterpolationProtocol {
        var key = "", args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s.replacingOccurrences(of: "%", with: "%%") }
        mutating func appendInterpolation<T>(_ v: T) { key += "%@"; args.append("\(v)") }
    }
}

/// a UI string held in a variable (e.g. a style name the AI gave in Cantonese)
func Lv(_ s: String) -> String { L(LText(stringLiteral: s)) }

/// the UI string in the user's language
func L(_ t: LText) -> String {
    let lang = Me.lang
    var s: String
    if lang == .en { s = Strs.table[t.key]?.en ?? t.key }
    else if lang == .zh { s = Strs.table[t.key]?.zh ?? Strs.zh(t.key) }
    else { s = t.key }
    if !t.args.isEmpty || s.contains("%%") {
        var out = "", i = 0, it = s.makeIterator()
        while let c = it.next() {
            if c == "%" , let n = it.next() {
                if n == "@" { out += i < t.args.count ? t.args[i] : ""; i += 1 } else { out.append(n) }
            } else { out.append(c) }
        }
        s = out
    }
    return Pad.words(Strs.script(s))
}

enum Strs {
    /// 簡體 when chosen
    static func script(_ s: String) -> String {
        // 簡體 is for mainland users: Mandarin is 普通话 there
        Me.hans ? (s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s).replacingOccurrences(of: "国语", with: "普通话") : s
    }
    /// Cantonese UI wording into written Chinese, for 國語 strings missing from the table
    static func zh(_ s: String) -> String {
        var s = s
        for (a, b) in phrases { s = s.replacingOccurrences(of: a, with: b) }
        return s
    }
    // longest first
    static let phrases: [(String, String)] = [
        ("廣東話", "國語"), ("粵語", "國語"), ("點解", "為什麼"), ("乜嘢", "什麼"), ("咩嘢", "什麼"), ("邊度", "哪裡"), ("邊個", "哪個"),
        ("唔該", "請"), ("唔使", "不用"), ("唔會", "不會"), ("唔到", "不到"), ("唔得", "不行"), ("冇咗", "沒了"),
        ("撳", "按"), ("揀", "選"), ("睇", "看"), ("嘅", "的"), ("咗", "了"), ("喺", "在"), ("係", "是"), ("唔", "不"),
        ("啲", "些"), ("嘢", "東西"), ("咁", "這樣"), ("冇", "沒有"), ("佢哋", "他們"), ("佢", "他"), ("哋", "們"),
        ("嚟", "來"), ("俾", "給"), ("畀", "給"), ("講", "說"), ("咩", "什麼"), ("乜", "什麼"), ("呢個", "這個"), ("嗰個", "那個"),
        ("呢", "這"), ("嗰", "那"), ("緊", "中"), ("晒", "完"), ("曬", "完"), ("吓", "一下"), ("囉", ""), ("喎", ""), ("㗎", ""), ("啦", "吧"),
    ]
    /// exact wording per UI string: [Cantonese key: (國語, English)] — see StringTable.swift
    static var table: [String: (zh: String, en: String)] { StringTable.all }
}
