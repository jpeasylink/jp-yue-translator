// Compares each vocabulary word's written reading with the reading macOS's Japanese dictionary gives.
// usage: swift tools/check_readings.swift JPYue/CourseData/course-N5-*.json
// Prints the words where the two differ, for a person to look at (the dictionary is not always right).
import Foundation

func deviceReading(_ s: String) -> String {
    let cf = s as CFString
    let tok = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, CFStringGetLength(cf)), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale)
    var out = ""
    while CFStringTokenizerAdvanceToNextToken(tok).rawValue != 0 {
        if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tok, kCFStringTokenizerAttributeLatinTranscription) as? String {
            out += latin.applyingTransform(.latinToHiragana, reverse: false) ?? latin
        } else {
            let r = CFStringTokenizerGetCurrentTokenRange(tok)
            out += (s as NSString).substring(with: NSRange(location: r.location, length: r.length))
        }
    }
    return out.applyingTransform(.hiraganaToKatakana, reverse: true) ?? out
}

/// 食[た]べる → (食べる, たべる)
func split(_ w: String) -> (String, String) {
    var text = "", reading = "", pending = ""
    var i = w.startIndex
    while i < w.endIndex {
        let c = w[i]
        if c == "[", let close = w[i...].firstIndex(of: "]") {
            reading += String(w[w.index(after: i)..<close]); pending = ""
            i = w.index(after: close); continue
        }
        text.append(c)
        let isKanji = c.unicodeScalars.contains { $0.properties.isIdeographic } || c == "々"
        if isKanji { pending.append(c) } else { reading += pending; pending = ""; reading.append(c) }
        i = w.index(after: i)
    }
    return (text, (reading + pending).applyingTransform(.hiraganaToKatakana, reverse: true) ?? reading)
}

var n = 0, diff = 0
for path in CommandLine.arguments.dropFirst() {
    guard let d = FileManager.default.contents(atPath: path),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let vocab0 = j["vocab"] as? [[String: Any]] else { continue }
    let vocab = vocab0 + ((j["extra"] as? [[String: Any]]) ?? [])
    for v in vocab {
        guard let w = v["w"] as? String, w.contains("[") else { continue }
        let (text, given) = split(w)
        let dev = deviceReading(text)
        n += 1
        if dev != given {
            diff += 1
            print("\((path as NSString).lastPathComponent)\t\(text)\tgiven: \(given)\tdictionary: \(dev)")
        }
    }
}
print("\(n) words with kanji, \(diff) differ from the dictionary")
