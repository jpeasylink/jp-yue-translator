import Foundation

enum Side: String, Codable, CaseIterable {
    case jp, hk
    var other: Side { self == .jp ? .hk : .jp }
    /// locale for Apple's speech recognizer and voices
    var locale: String { self == .jp ? "ja-JP" : "zh-HK" }
    var name: String { self == .jp ? "日本語" : "廣東話" }
    var listen: String { self == .jp ? "聞いています…" : "聽緊…" }
    var prep: String { self == .jp ? "準備中…" : "準備緊…" }
    var idle: String { self == .jp ? "マイクを押して話す" : "撳咪講嘢" }
    var busy: String { self == .jp ? "翻訳中…" : "翻譯緊…" }
    var empty: String { self == .jp ? "ここに広東語の翻訳が表示されます。" : "日文翻譯會喺度顯示。" }
    var placeholder: String { self == .jp ? "日本語で入力…" : "打廣東話…" }
    var send: String { self == .jp ? "翻訳" : "翻譯" }
    var play: String { self == .jp ? "🔊 再生" : "🔊 讀出" }
    var fix: String { self == .jp ? "✏️ 修正" : "✏️ 改" }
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
    static let log = "log", convos = "convos", handsFree = "handsFree", airpods = "airpods"
}

extension UserDefaults {
    func str(_ k: String, _ d: String) -> String { string(forKey: k) ?? d }
    func flag(_ k: String, _ d: Bool) -> Bool { object(forKey: k) == nil ? d : bool(forKey: k) }
    func num(_ k: String, _ d: Double) -> Double { object(forKey: k) == nil ? d : double(forKey: k) }
}
