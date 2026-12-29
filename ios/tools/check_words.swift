// Tap-a-word lookup and the conjugation tables. From ios/:
//   (cat JPYue/Dict.swift JPYue/Conjugate.swift JPYue/Furigana.swift tools/check_words.swift) > /tmp/checkwords/main.swift && swiftc -o /tmp/checkwords/run /tmp/checkwords/main.swift && /tmp/checkwords/run JPYue/dict.sqlite
enum Me { enum C { case hk, tw, cn, en }; static var choice = C.hk }
enum Strs { static func script(_ s: String) -> String { s } }
enum Claude { static func stream(_ p: String, model: String, onText: (String) -> Void) async throws -> String { "" } }
enum K { static let extras = "extras" }
extension UserDefaults { func flag(_ k: String, _ d: Bool) -> Bool { d } }
let db = DictDB(URL(fileURLWithPath: CommandLine.arguments[1]))
var bad = 0
/// sentence with readings, the character tapped (first place it is found), the word expected on top
let taps: [(String, String, String)] = [
    ("昨日[きのう]、友達[ともだち]と寿司[すし]を食[た]べました。", "べ", "食べる"), ("昨日[きのう]、友達[ともだち]と寿司[すし]を食[た]べました。", "ま", "食べる"),
    ("昨日[きのう]、友達[ともだち]と寿司[すし]を食[た]べました。", "達", "友達"), ("昨日[きのう]、友達[ともだち]と寿司[すし]を食[た]べました。", "を", "を"),
    ("今日[きょう]は暑[あつ]いですね。", "今", "今日"), ("今日[きょう]は暑[あつ]いですね。", "は", "は"), ("今日[きょう]は暑[あつ]いですね。", "暑", "暑い"),
    ("東京[とうきょう]に行[い]ってきました。", "行", "行く"), ("会議[かいぎ]を行[おこな]った。", "行", "行う"),
    ("車検証[しゃけんしょう]を見[み]せていただけますか？", "検", "車検証"), ("車検証[しゃけんしょう]を見[み]せていただけますか？", "見", "見せる"),
    ("新幹線[しんかんせん]に乗[の]りたくなかった。", "乗", "乗る"), ("図書館[としょかん]で勉強[べんきょう]しています。", "強", "勉強"),
    ("日本語[にほんご]が話[はな]せるようになりたい。", "話", "話せる"), ("雨[あめ]が降[ふ]っているから、傘[かさ]を持[も]って行[い]こう。", "降", "雨が降る+降る"),
    ("この料理[りょうり]は美味[おい]しくないです。", "味", "美味しい"), ("コンビニでコーヒーを買[か]った。", "ビ", "コンビニ"), ("コンビニでコーヒーを買[か]った。", "買", "買う"),
    ("手[て]を洗[あら]ってください。", "洗", "洗う"), ("先生[せんせい]に叱[しか]られた。", "叱", "叱る"), ("それはちょっと難[むずか]しいですね。", "ち", "ちょっと難しい+一寸"), ("車[くるま]に気[き]をつけてください。", "つ", "気をつける+付ける"), ("よろしくお願[ねが]いします。", "願", "よろしくお願いします+お願い"),
    ("子供[こども]に手伝[てつだ]わせたくない。", "伝", "手伝う"), ("これはペンです。", "こ", "此れ"), ("空港[くうこう]まで二時間[にじかん]かかる。", "空", "空港"), ("もう一度[いちど]言[い]ってもらえますか。", "言", "言う")]
for (s, c, want) in taps {
    let p = Furigana.parse(s), at = (p.text as NSString).range(of: c).location
    let t = Date(); let w = await db.word(in: p.text, at: at, rb: p.pairs); let ms = Int(Date().timeIntervalSince(t) * 1000)
    let parts = want.components(separatedBy: "+")
    if w.map({ Array($0.entries.prefix(parts.count).map(\.word)) }) != parts { bad += 1; print("✗ \(p.text) [\(c)]: want \(want), got \(w?.surface ?? "-") \(w?.entries.prefix(4).map(\.word) ?? [])") }
    if ms > 250 { bad += 1; print("✗ slow \(ms) ms \(p.text)") }
}
/// word, kana, kind: some of its forms
let forms: [(String, String, String, [String: String])] = [
    ("書く", "かく", "v5k", ["て形": "書いて", "可能形": "書ける", "意向形": "書こう", "使役受身形": "書かせられる", "否定（ない形）": "書かない", "過去（た形）": "書いた"]),
    ("行く", "いく", "v5k-s", ["て形": "行って", "過去（た形）": "行った", "命令形": "行け"]), ("泳ぐ", "およぐ", "v5g", ["て形": "泳いで", "過去（た形）": "泳いだ", "假定（たら）": "泳いだら"]),
    ("買う", "かう", "v5u", ["否定（ない形）": "買わない", "受身形（被動）": "買われる", "て形": "買って"]), ("待つ", "まつ", "v5t", ["意向形": "待とう", "否定（ない形）": "待たない"]),
    ("食べる", "たべる", "v1", ["可能形": "食べられる", "命令形": "食べろ", "意向形": "食べよう", "過去否定": "食べなかった"]), ("する", "する", "vs-i", ["可能形": "できる", "受身形（被動）": "される", "否定（ない形）": "しない"]),
    ("勉強", "べんきょう", "vs", ["て形": "勉強して", "可能形": "勉強できる"]), ("ある", "ある", "v5r-i", ["否定（ない形）": "ない", "過去否定": "なかった"]), ("くれる", "くれる", "v1-s", ["命令形": "くれ"]),
    ("いい", "いい", "adj-ix", ["否定": "よくない", "過去式": "よかった", "現在式": "いい"]), ("高い", "たかい", "adj-i", ["否定": "高くない", "副詞（〜く）": "高く"]), ("静か", "しずか", "adj-na", ["修飾名詞（〜な）": "静かな"]),
    ("死ぬ", "しぬ", "v5n", ["て形": "死んで"]), ("愛する", "あいする", "vs-s", ["否定（ない形）": "愛さない"]), ("なさる", "なさる", "v5aru", ["命令形": "なさい"])]
for (w, k, pos, want) in forms {
    let t = Conjugate.table(word: w, kana: k, pos: pos)
    for (n, f) in want where t?.rows.first(where: { $0.id == n })?.plain?.text != f { bad += 1; print("✗ \(w) \(n): want \(f), got \(t?.rows.first { $0.id == n }?.plain?.text ?? "-")") }
}
let kuru = Conjugate.table(word: "来る", kana: "くる", pos: "vk")!
if kuru.rows[1].plain?.kana != "こない" || kuru.rows[0].polite?.kana != "きます" || kuru.rows[1].plain?.text != "来ない" { bad += 1; print("✗ 来る") }
print(bad == 0 ? "all \(taps.count + forms.count + 1) OK" : "\(bad) problems")
exit(bad == 0 ? 0 : 1)
