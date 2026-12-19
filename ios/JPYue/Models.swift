import Foundation

/// a language either person can speak
enum Lang: String, Codable, CaseIterable, Identifiable {
    case ja, yue, en
    var id: String { rawValue }
    /// locale for Apple's speech recognizer and voices
    var locale: String { switch self { case .ja: "ja-JP"; case .yue: "zh-HK"; case .en: "en-US" } }
    /// its own name, on the language chip
    var name: String { switch self { case .ja: "日本語"; case .yue: "廣東話"; case .en: "English" } }
    /// in Cantonese, for menus
    var label: String { switch self { case .ja: "日文"; case .yue: "廣東話"; case .en: "英文" } }
    var short: String { switch self { case .ja: "日"; case .yue: "粵"; case .en: "EN" } }
    var english: String { switch self { case .ja: "Japanese"; case .yue: "Hong Kong Cantonese"; case .en: "English" } }
    /// pick the text for someone who speaks this language
    func t(_ ja: String, _ yue: String, _ en: String) -> String { switch self { case .ja: ja; case .yue: yue; case .en: en } }
    /// the name of another language, in this one
    func nameOf(_ l: Lang) -> String {
        t(["ja": "日本語", "yue": "広東語", "en": "英語"][l.rawValue]!, l.label, ["ja": "Japanese", "yue": "Cantonese", "en": "English"][l.rawValue]!)
    }
}

/// a half of the screen: jp = the top (the other person), hk = the bottom (me). Each picks its language.
enum Side: String, Codable, CaseIterable {
    case jp, hk
    var other: Side { self == .jp ? .hk : .jp }
    var langKey: String { self == .jp ? K.langTop : K.langBottom }
    var lang: Lang { Lang(rawValue: UserDefaults.standard.str(langKey, self == .jp ? "ja" : "yue")) ?? (self == .jp ? .ja : .yue) }
    /// set this side's language; if the other side had it, they swap
    func setLang(_ l: Lang) {
        let old = lang
        if other.lang == l { UserDefaults.standard.set(old.rawValue, forKey: other.langKey) }
        UserDefaults.standard.set(l.rawValue, forKey: langKey)
    }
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
    var placeholder: String { lang.t("日本語で入力…", "打廣東話…", "Type in English…") }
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
    static let list: [(id: String, label: String)] = [
        ("general", "主題：一般"),
        ("shopping", "🛍 購物／代購"),
        ("food", "🍜 餐廳／食物"),
        ("business", "💼 商務／供應商"),
        ("travel", "🚃 交通／酒店"),
        ("car", "🚗 買車／汽車"),
        ("medical", "🏥 醫療／藥房"),
        ("casual", "💬 朋友傾偈"),
        ("custom", "✏️ 自己輸入（喺設定寫）"),
    ]
    static let text: [String: String] = [
        "shopping": "Shopping and proxy buying (代購) in Japan: products, brands, sizes, colours, stock, prices, tax-free, discounts, payment, shipping and receipts. Use the usual shop terms on both sides (e.g. 在庫, 免税, 取り置き, 送料; 有冇貨, 退稅, 留貨, 運費).",
        "food": "Restaurant and food: ordering, menu items, ingredients, allergies, portions, recommendations, the bill. Keep dish names recognisable (give the Japanese dish name when translating into Cantonese if it helps).",
        "business": "Business talk with a supplier or partner: orders, quantities, wholesale prices, invoices, delivery dates, contracts. Use polite business Japanese (丁寧語/謙譲語) and clear Cantonese.",
        "car": "Buying a car: models, grades, specs, mileage, condition, accident history, price, trade-in, loans, insurance, 車検 and registration, delivery. Use the usual car-dealer terms on both sides.",
        "travel": "Travel: trains, taxis, directions, hotels, check-in, luggage, tickets and times.",
        "medical": "Medical or pharmacy: symptoms, medicine names, dosage, allergies. Be exact and do not soften or add anything.",
        "casual": "Casual chat between friends: use casual Japanese (タメ口) and relaxed Cantonese.",
    ]
}

/// settings keys, read through UserDefaults (also bound with @AppStorage in the views)
enum K {
    static let key = "apiKey", model = "model", effort = "effort", speak = "autoSpeak", flat = "flat"
    static let silence = "silence", topic = "topic", custom = "customTopic", note = "note", extras = "extras"
    static let log = "log", convos = "convos", handsFree = "handsFree", airpods = "airpods", langTop = "langTop", langBottom = "langBottom", rate = "rate", capSize = "capSize", record = "record", openTranslator = "openTranslator"
}

extension UserDefaults {
    func str(_ k: String, _ d: String) -> String { string(forKey: k) ?? d }
    func flag(_ k: String, _ d: Bool) -> Bool { object(forKey: k) == nil ? d : bool(forKey: k) }
    func num(_ k: String, _ d: Double) -> Double { object(forKey: k) == nil ? d : double(forKey: k) }
}
