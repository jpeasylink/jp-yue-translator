// Build 65 check: every word that gets a reading must sit in ONE font run, or Core Text splits its reading
// and leaves a gap between the kanji (経営 came out as 経 [PingFang HK] + 営 [PingFang SC]).
// RubyText sets Japanese in Hiragino Sans; this checks that Hiragino Sans has every kanji and kana the app shows
// with a reading, and that a ruby line built like RubyText keeps 経営 in one glyph run.
// Run: swift tools/check_ruby_fonts.swift
import CoreText
import Foundation

let font = CTFontCreateWithName("HiraginoSans-W3" as CFString, 20, nil)
var errors = 0

func covered(_ s: String) -> Bool {
    let u = Array(s.utf16)
    var g = [CGGlyph](repeating: 0, count: u.count)
    return CTFontGetGlyphsForCharacters(font, u, &g, u.count)
}

// 1. the line from Keith's screenshot: 経営 must be one run, with its reading on it
let sentence = "日本で会社を経営するには、「経営・管理ビザ」が必要だそうですね。"
let s = NSMutableAttributedString(string: sentence, attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTLanguageAttributeName as String): "ja"])
let ns = sentence as NSString
var from = 0
while true {
    let r = ns.range(of: "経営", range: NSRange(location: from, length: ns.length - from))
    if r.location == NSNotFound { break }
    let ruby = CTRubyAnnotationCreateWithAttributes(.center, .auto, .before, "けいえい" as CFString,
                                                    [kCTRubyAnnotationSizeFactorAttributeName: 0.5] as CFDictionary)
    s.addAttribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), value: ruby, range: r)
    from = r.location + r.length
}
let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(s)) as! [CTRun]
for run in runs {
    let r = CTRunGetStringRange(run)
    let t = ns.substring(with: NSRange(location: r.location, length: r.length))
    let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
    let name = CTFontCopyPostScriptName(f) as String
    if name != "HiraginoSans-W3" { print("ERROR run \(t) is in \(name)"); errors += 1 }
}
if !covered("経営") { print("ERROR Hiragino Sans lacks 経営"); errors += 1 }

// 2. every word with a reading in the course data
let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "JPYue/CourseData")
var chars = Set<Character>()
let re = try! NSRegularExpression(pattern: "([\\p{Han}々ヶぁ-ヿ]+)\\[")
for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "json" {
    guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
    let n = text as NSString
    for m in re.matches(in: text, range: NSRange(location: 0, length: n.length)) {
        for c in n.substring(with: m.range(at: 1)) { chars.insert(c) }
    }
}
let missing = chars.filter { !covered(String($0)) }.map(String.init).sorted()
if !missing.isEmpty { print("ERROR Hiragino Sans lacks: \(missing.joined())"); errors += missing.count }
print("checked \(chars.count) characters with readings, \(runs.count) runs in the sample line: \(errors) errors")
exit(errors == 0 ? 0 : 1)
