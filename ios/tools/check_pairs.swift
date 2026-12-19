// Every kanji[reading] pair used anywhere in the course, compared with macOS's Japanese dictionary reading of the
// kanji on its own. Prints the distinct pairs that differ, with one place each is used, for a person to review.
// usage: swift tools/check_pairs.swift JPYue/CourseData/*.json
import Foundation

func deviceReading(_ s: String) -> String {
    let cf = s as CFString
    let tok = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, CFStringGetLength(cf)), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale)
    var out = ""
    while CFStringTokenizerAdvanceToNextToken(tok).rawValue != 0 {
        if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tok, kCFStringTokenizerAttributeLatinTranscription) as? String {
            out += latin.applyingTransform(.latinToHiragana, reverse: false) ?? latin
        }
    }
    return out
}
let re = try! NSRegularExpression(pattern: "([\\p{Han}々ヶ]+)\\[([^\\]]+)\\]")
var seen = Set<String>(), n = 0, diff = 0
func walk(_ v: Any, _ file: String) {
    if let s = v as? String {
        let ns = s as NSString
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let k = ns.substring(with: m.range(at: 1)), r = ns.substring(with: m.range(at: 2))
            let key = k + "|" + r
            if seen.contains(key) { continue }
            seen.insert(key); n += 1
            let d = deviceReading(k)
            if d != r { diff += 1; print("\(k)\t\(r)\t\(d)\t\(file)\t\(s.prefix(60))") }
        }
    } else if let a = v as? [Any] { a.forEach { walk($0, file) } }
    else if let o = v as? [String: Any] { o.values.forEach { walk($0, file) } }
}
for path in CommandLine.arguments.dropFirst() {
    if let d = FileManager.default.contents(atPath: path), let j = try? JSONSerialization.jsonObject(with: d) {
        walk(j, (path as NSString).lastPathComponent)
    }
}
print("\(n) distinct kanji/reading pairs, \(diff) differ from the dictionary")
