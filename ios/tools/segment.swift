// Finds which dictionary words a sentence has, for build_examples.py. stdin: id TAB sentence with [readings]; stdout: id TAB entry ids
//   (cat JPYue/Dict.swift JPYue/Furigana.swift tools/segment.swift) > main.swift && swiftc -O -o segment main.swift && ./segment JPYue/dict.sqlite < in > out
enum Me { enum C { case hk, tw, cn, en }; static var choice = C.hk }
enum Claude { static func stream(_ p: String, model: String, onText: (String) -> Void) async throws -> String { "" } }
enum K { static let extras = "extras" }
extension UserDefaults { func flag(_ k: String, _ d: Bool) -> Bool { d } }
enum Strs { static func script(_ s: String) -> String { s } }
let db = DictDB(URL(fileURLWithPath: CommandLine.arguments[1]))
while let line = readLine() {
    let f = line.components(separatedBy: "\t")
    let p = Furigana.parse(f[1]), n = (p.text as NSString).length
    var at = 0, ids: [Int] = []
    while at < n {
        guard let w = await db.word(in: p.text, at: at, rb: p.pairs) else { at += 1; continue }
        ids += w.entries.prefix(w.entries.first?.phrase == true ? 2 : 1).map(\.id)
        at += max(1, (w.surface as NSString).length)
    }
    print(f[0] + "\t" + ids.map(String.init).joined(separator: " "))
}
