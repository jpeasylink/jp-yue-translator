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
    /// 簡體: Chinese UI and AI output in simplified characters (Cantonese and Mandarin only)
    static var hans: Bool { lang.chinese && UserDefaults.standard.string(forKey: K.script) == "hans" }
    /// Mandarin speech recognition and voice: Taiwan (default) or mainland
    static var mandarinLocale: String { UserDefaults.standard.string(forKey: K.mandarin) == "cn" ? "zh-CN" : "zh-TW" }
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
    return Strs.script(s)
}

enum Strs {
    /// 簡體 when chosen
    static func script(_ s: String) -> String {
        Me.hans ? (s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s) : s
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
