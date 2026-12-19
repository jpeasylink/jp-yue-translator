import Foundation

/// a language either person can speak
enum Lang: String, Codable, CaseIterable, Identifiable {
    // build 45: the other person always speaks Japanese; I speak Cantonese, Mandarin (國語) or English (Me.lang)
    case ja, yue, zh, en
    var id: String { rawValue }
    /// locale for Apple's speech recognizer and voices
    var locale: String { switch self { case .ja: "ja-JP"; case .yue: "zh-HK"; case .zh: Me.mandarinLocale; case .en: "en-US" } }
    /// its own name, on the language chip
    var name: String { switch self { case .ja: "日本語"; case .yue: "廣東話"; case .zh: Me.hans ? "普通话" : "國語"; case .en: "English" } }
    /// in the user's language, for menus
    var label: String { switch self { case .ja: L("日文"); case .yue: L("廣東話"); case .zh: L("國語"); case .en: L("英文") } }
    var short: String { switch self { case .ja: "日"; case .yue: "粵"; case .zh: "國"; case .en: "EN" } }
    var english: String { switch self { case .ja: "Japanese"; case .yue: "Hong Kong Cantonese"; case .zh: "Mandarin Chinese"; case .en: "English" } }
    /// pick the text for someone who speaks this language (國語 gets the Cantonese text in written Chinese)
    func t(_ ja: String, _ yue: String, _ en: String) -> String {
        switch self { case .ja: ja; case .yue: Strs.script(yue); case .zh: Strs.script(Strs.table[yue]?.zh ?? Strs.zh(yue)); case .en: en }
    }
    /// the name of another language, in this one
    func nameOf(_ l: Lang) -> String {
        t(["ja": "日本語", "yue": "広東語", "zh": "中国語", "en": "英語"][l.rawValue]!, l.label, ["ja": "Japanese", "yue": "Cantonese", "zh": "Mandarin", "en": "English"][l.rawValue]!)
    }
    var chinese: Bool { self == .yue || self == .zh }
    /// how the AI should write this language
    var writing: String {
        let script = Me.hans ? "Simplified Chinese characters" : "Traditional Chinese characters"
        switch self {
        case .ja: return "natural Japanese"
        case .yue: return "natural spoken Hong Kong Cantonese, written in \(script) with colloquial Cantonese words (係、唔、咗、嘅、喺、佢、乜嘢 etc.), not Standard Written Chinese and not Mandarin"
        case .zh: return Me.hans
            ? "natural standard written Chinese as a mainland China Mandarin speaker would say it (普通话), in Simplified Chinese characters with mainland wording (e.g. 出租车, 地铁, 视频, 软件); never use Cantonese colloquial words such as 系、唔、咗、嘅、喺、佢"
            : "natural standard written Chinese as a Taiwan Mandarin speaker would say it (國語), in Traditional Chinese characters with Taiwan wording (e.g. 計程車, 捷運, 影片, 軟體); never use Cantonese colloquial words such as 係、唔、咗、嘅、喺、佢"
        case .en: return "natural, clear English"
        }
    }
}

/// a half of the screen: jp = the top (the other person), hk = the bottom (me). Each picks its language.
enum Side: String, Codable, CaseIterable {
    case jp, hk
    var other: Side { self == .jp ? .hk : .jp }
    /// build 45: the other person (top) always speaks Japanese; the bottom is me, in 「我嘅語言」
    var lang: Lang { self == .jp ? .ja : Me.lang }
    var locale: String { lang.locale }
    var name: String { lang.name }
    var listen: String { lang.t("聞いています…", "聽緊…", "Listening…") }
    var prep: String { lang.t("準備中…", "準備緊…", "Getting ready…") }
    var idle: String { lang.t("マイクを押して話す", "撳咪講嘢", "Tap the mic to speak") }
    var busy: String { lang.t("翻訳中…", "翻譯緊…", "Translating…") }
    var empty: String {
        let o = lang.nameOf(other.lang)
        return lang.t("ここに\(o)の翻訳が表示されます。", "\(o)翻譯會喺度顯示。", "Translations from \(o) appear here.")
    }
    var placeholder: String { lang.t("日本語で入力…", lang == .zh ? "輸入國語…" : "打廣東話…", "Type in English…") }
}

struct Msg: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: Side
    var src: String
    var out: String = ""
    var done = false
    var failed = false
    /// only a backchannel like はい／なるほど: not translated or read out
    var skipped: Bool? = nil
    /// what the AI thinks was really said, when speech was likely misheard
    var guess = ""
    /// back-translation of the Japanese, for the Cantonese speaker to check
    var yue = ""
    var en = ""
    /// [word, hiragana reading] pairs for the Japanese text
    var rb: [[String]]? = nil
    /// when it was said (missing in conversations saved by build 1-3)
    var at: Date? = Date()
    /// languages said in and translated into (missing before build 6: then Japanese top, Cantonese bottom)
    var lang: Lang? = nil
    var to: Lang? = nil
    /// file name of the recording of what was said (see Clips)
    var audio: String? = nil
    var srcLang: Lang { lang ?? (from == .jp ? .ja : .yue) }
    var outLang: Lang { to ?? (from == .jp ? .yue : .ja) }
    /// the side in the user's own language (Cantonese, Mandarin or English)
    var mine: Lang { srcLang == .ja ? outLang : srcLang }
    /// the Japanese text in it, if any (gets kana readings)
    var jaText: String? { srcLang == .ja ? src : (outLang == .ja ? out : nil) }
}

/// a finished conversation, kept in the history list
struct Convo: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var topic: String
    var msgs: [Msg]
    var summary = ""
}

enum Topics {
    static var list: [(id: String, label: String)] { [
        ("general", L("主題：一般")),
        ("shopping", L("🛍 購物／代購")),
        ("food", L("🍜 餐廳／食物")),
        ("business", L("💼 商務／供應商")),
        ("travel", L("🚃 交通／酒店")),
        ("car", L("🚗 買車／汽車")),
        ("medical", L("🏥 醫療／藥房")),
        ("casual", L("💬 朋友傾偈")),
        ("custom", L("✏️ 自己輸入（喺設定寫）")),
    ] }
    static let text: [String: String] = [
        "shopping": "Shopping and proxy buying (代購) in Japan: products, brands, sizes, colours, stock, prices, tax-free, discounts, payment, shipping and receipts. Use the usual shop terms on both sides (e.g. 在庫, 免税, 取り置き, 送料; 有冇貨, 退稅, 留貨, 運費).",
        "food": "Restaurant and food: ordering, menu items, ingredients, allergies, portions, recommendations, the bill. Keep dish names recognisable (give the Japanese dish name when translating into Cantonese if it helps).",
        "business": "Business talk with a supplier or partner: orders, quantities, wholesale prices, invoices, delivery dates, contracts. Use polite business Japanese (丁寧語/謙譲語) and clear Cantonese.",
        "car": "Buying a car: models, grades, specs, mileage, condition, accident history, price, trade-in, loans, insurance, 車検 and registration, delivery. Use the usual car-dealer terms on both sides.",
        "travel": "Travel: trains, taxis, directions, hotels, check-in, luggage, tickets and times.",
        "medical": "Medical or pharmacy: symptoms, medicine names, dosage, allergies. Be exact and do not soften or add anything.",
        "casual": "Casual chat between friends: use casual Japanese (タメ口) and relaxed, casual wording on the other side.",
    ]
}

/// settings keys, read through UserDefaults (also bound with @AppStorage in the views)
enum K {
    static let key = "apiKey", model = "model", effort = "effort", speak = "autoSpeak", flat = "flat"
    static let silence = "silence", topic = "topic", custom = "customTopic", note = "note", extras = "extras"
    static let log = "log", convos = "convos", handsFree = "handsFree", airpods = "airpods", langTop = "langTop", langBottom = "langBottom", rate = "rate", capSize = "capSize", record = "record", openTranslator = "openTranslator"
    static let myLang = "myLang", script = "script", mandarin = "mandarinAccent"
}

extension UserDefaults {
    func str(_ k: String, _ d: String) -> String { string(forKey: k) ?? d }
    func flag(_ k: String, _ d: Bool) -> Bool { object(forKey: k) == nil ? d : bool(forKey: k) }
    func num(_ k: String, _ d: Double) -> Double { object(forKey: k) == nil ? d : double(forKey: k) }
}
