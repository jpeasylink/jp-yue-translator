// Looks words up in the built dictionary the way the App does. From ios/:
//   (cat JPYue/Dict.swift JPYue/Furigana.swift tools/check_dict.swift) > /tmp/checkdict/main.swift && swiftc -o /tmp/checkdict/run /tmp/checkdict/main.swift && /tmp/checkdict/run JPYue/dict.sqlite
enum Me { enum C { case hk, tw, cn, en }; static var choice = C.hk }
enum Claude { static func stream(_ p: String, model: String, onText: (String) -> Void) async throws -> String { "" } }
enum K { static let extras = "extras" }
extension UserDefaults { func flag(_ k: String, _ d: Bool) -> Bool { d } }
enum Strs { static func script(_ s: String) -> String { s } }
let db = DictDB(URL(fileURLWithPath: CommandLine.arguments[1]))
var bad = 0
/// typed → a word that must be in the first `top` results
let words: [(String, String, Int)] = [
    ("食べる", "食べる", 1), ("たべる", "食べる", 1), ("taberu", "食べる", 1), ("タベル", "食べる", 1), ("食べました", "食べる", 1), ("食べられなかった", "食べる", 2),
    ("食べさせられた", "食べる", 3), ("飲んでいる", "飲む", 2), ("行って", "行く", 3), ("書いた", "書く", 2), ("泳いで", "泳ぐ", 2), ("話しました", "話す", 2), ("待って", "待つ", 3),
    ("買いたくなかった", "買う", 2), ("高くなかった", "高い", 1), ("勉強しています", "勉強", 1), ("勉強する", "勉強", 1), ("来ました", "来る", 2), ("きました", "来る", 6), ("読める", "読む", 3),
    ("死んだ", "死ぬ", 3), ("遊んでた", "遊ぶ", 2), ("帰ろう", "帰る", 2), ("コンピューター", "コンピュータ", 1), ("愛してる", "愛する", 1), ("卒業しました", "卒業", 1), ("します", "為る", 2), ("経済", "経済", 1), ("それ", "其れ", 1), ("よろしく", "宜しく", 1), ("美味しそう", "美味しい", 2),
    ("手伝ってください", "手伝う", 1), ("shinkansen", "新幹線", 1), ("がっこう", "学校", 1)]
let meanings: [(String, String, Int)] = [("eat", "食べる", 4), ("school", "学校", 3), ("dictionary", "辞書", 4), ("cheap", "安い", 5),
    ("學校", "学校", 2), ("学校", "学校", 2), ("经济", "経済", 1), ("經濟", "経済", 1), ("冰箱", "冷蔵庫", 3), ("計程車", "タクシー", 3), ("的士", "タクシー", 3), ("便宜", "安い", 6), ("蘋果", "林檎", 3)]
for (q, want, top) in words {
    let t = Date(); let r = await db.search(q).words; let ms = Date().timeIntervalSince(t) * 1000
    if !r.prefix(top).contains(where: { $0.word == want }) { bad += 1; print("✗ \(q): want \(want), got", r.prefix(5).map(\.word)) }
    if ms > 150 { bad += 1; print("✗ slow \(q): \(Int(ms)) ms") }
}
for (q, want, top) in meanings {
    let r = await db.search(q).meanings
    if !r.prefix(top).contains(where: { $0.word == want }) { bad += 1; print("✗ \(q): want \(want), got", r.prefix(6).map(\.word)) }
}
for q in ["し", "a", "日", "か"] { let t = Date(); _ = await db.search(q); print("time \(q): \(Int(Date().timeIntervalSince(t) * 1000)) ms") }
print(bad == 0 ? "all \(words.count + meanings.count) lookups OK" : "\(bad) problems")
exit(bad == 0 ? 0 : 1)
