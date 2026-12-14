import SwiftUI
import UIKit
import CoreText

/// Japanese text with hiragana readings over the kanji (furigana).
/// Claude gives [word, reading] pairs; we place them on the original text ourselves, so the Japanese is never changed.
struct RubyText: UIViewRepresentable {
    let text: String
    let rb: [[String]]?
    var size: CGFloat = 16
    var color: UIColor = .label

    func makeUIView(context: Context) -> UILabel {
        let l = UILabel()
        l.numberOfLines = 0
        l.lineBreakMode = .byCharWrapping
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    func updateUIView(_ l: UILabel, context: Context) { l.attributedText = attributed() }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }

    private func attributed() -> NSAttributedString {
        let anns = Self.annotations(text, rb)
        // taller lines leave room above each line for the readings
        let ps = NSMutableParagraphStyle()
        if !anns.isEmpty { ps.minimumLineHeight = size * 1.9 }
        ps.lineBreakMode = .byCharWrapping
        let base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: ps]
        let out = NSMutableAttributedString()
        let ns = text as NSString
        var pos = 0
        for (range, r) in anns {
            out.append(NSAttributedString(string: ns.substring(with: NSRange(location: pos, length: range.location - pos)), attributes: base))
            // the reading goes over the kanji only, not over kana in the word (e.g. 食べる → 食 over た)
            for (piece, reading) in Self.split(ns.substring(with: range), r) {
                if let reading {
                    let ruby = CTRubyAnnotationCreateWithAttributes(.center, .auto, .before, reading as CFString,
                                                                    [kCTRubyAnnotationSizeFactorAttributeName: 0.5] as CFDictionary)
                    var a = base
                    a[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = ruby
                    out.append(NSAttributedString(string: piece, attributes: a))
                } else {
                    out.append(NSAttributedString(string: piece, attributes: base))
                }
            }
            pos = range.location + range.length
        }
        out.append(NSAttributedString(string: ns.substring(from: pos), attributes: base))
        return out
    }

    /// where each reading goes: Claude's [word, reading] pairs first, then any kanji they missed,
    /// read on the device (build 25: Claude sometimes leaves words out)
    static func annotations(_ text: String, _ rb: [[String]]?) -> [(NSRange, String)] {
        let ns = text as NSString
        var anns: [(NSRange, String)] = []
        var pos = 0
        for pair in rb ?? [] {
            guard pair.count == 2 else { continue }
            let w = pair[0], r = pair[1]
            guard !w.isEmpty, !r.isEmpty, w != r, w.contains(where: isKanji) else { continue }
            // a word with digits or letters in it (2018年式): its reading also covers them, so leave it to the device
            guard w.allSatisfy({ isKanji($0) || isKana($0) }) else { continue }
            let found = ns.range(of: w, options: [], range: NSRange(location: pos, length: ns.length - pos))
            guard found.location != NSNotFound else { continue }
            anns.append((found, r))
            pos = found.location + found.length
        }
        // readings switched off in settings and none from Claude: show none
        if (rb ?? []).isEmpty && !UserDefaults.standard.flag(K.extras, true) { return [] }
        // read each stretch between Claude's words on its own: the device splits words better
        // without the words around them (車両の車検証 → 車/検証, but 車検証 alone → 車検/証)
        var gaps: [NSRange] = []
        var at = 0
        for (range, _) in anns.sorted(by: { $0.0.location < $1.0.location }) {
            if range.location > at { gaps.append(NSRange(location: at, length: range.location - at)) }
            at = max(at, range.location + range.length)
        }
        if at < ns.length { gaps.append(NSRange(location: at, length: ns.length - at)) }
        // and cut each stretch where a new kanji word starts after kana (の車検証を → の / 車検証を)
        var pieces: [NSRange] = []
        for g in gaps {
            var start = g.location, i = g.location, prevKanji = true
            for c in ns.substring(with: g) {
                let k = isKanji(c)
                if k && !prevKanji && i > start { pieces.append(NSRange(location: start, length: i - start)); start = i }
                prevKanji = k
                i += c.utf16.count
            }
            if i > start { pieces.append(NSRange(location: start, length: i - start)) }
        }
        for g in pieces {
            for (range, r) in deviceReadings(ns.substring(with: g)) {
                anns.append((NSRange(location: g.location + range.location, length: range.length), r))
            }
        }
        return anns.sorted { $0.0.location < $1.0.location }
    }

    /// hiragana readings of the words with kanji, from iOS's own Japanese dictionary
    static func deviceReadings(_ text: String) -> [(NSRange, String)] {
        let cf = text as CFString
        let tok = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, CFStringGetLength(cf)), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale)
        let ns = text as NSString
        var out: [(NSRange, String)] = []
        while CFStringTokenizerAdvanceToNextToken(tok) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tok)
            let range = NSRange(location: r.location, length: r.length)
            let w = ns.substring(with: range)
            guard w.contains(where: isKanji), w.allSatisfy({ isKanji($0) || isKana($0) }),
                  let latin = CFStringTokenizerCopyCurrentTokenAttribute(tok, kCFStringTokenizerAttributeLatinTranscription) as? String
            else { continue }
            let m = NSMutableString(string: latin)
            CFStringTransform(m, nil, kCFStringTransformLatinHiragana, false)
            let reading = m as String
            // only a clean kana reading (no letters left over)
            guard !reading.isEmpty, reading.allSatisfy(isKana) else { continue }
            out.append((range, reading))
        }
        return out
    }

    static func isKana(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { (0x3041...0x30FF).contains($0.value) || $0.value == 0x30FC }
    }

    static func isKanji(_ c: Character) -> Bool {
        c.unicodeScalars.contains { $0.properties.isIdeographic } || c == "々" || c == "ヶ"
    }

    private static func hira(_ s: String) -> String {
        s.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
    }

    /// cut a word into kanji runs and kana runs, and give each kanji run its part of the reading
    static func split(_ word: String, _ reading: String) -> [(String, String?)] {
        var runs: [(String, Bool)] = []
        for c in word {
            let k = isKanji(c)
            if let last = runs.last, last.1 == k { runs[runs.count - 1].0.append(c) } else { runs.append((String(c), k)) }
        }
        let r = hira(reading)
        guard runs.contains(where: { $0.1 }) else { return [(word, nil)] }
        // match the kana runs inside the reading; the kanji runs take what is between them
        var pattern = "^"
        for (text, k) in runs { pattern += k ? "(.+?)" : NSRegularExpression.escapedPattern(for: hira(text)) }
        pattern += "$"
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: r, range: NSRange(r.startIndex..., in: r)) {
            var out: [(String, String?)] = []
            var g = 1
            for (text, k) in runs {
                if k, let rg = Range(m.range(at: g), in: r) { out.append((text, String(r[rg]))); g += 1 } else { out.append((text, nil)) }
            }
            return out
        }
        // otherwise only trim kana that the word and the reading share at the ends
        let w = Array(word), rr = Array(r)
        var pre = 0, suf = 0
        while pre < w.count, pre < rr.count, !isKanji(w[pre]), hira(String(w[pre])) == String(rr[pre]) { pre += 1 }
        while suf < w.count - pre, suf < rr.count - pre, !isKanji(w[w.count - 1 - suf]),
              hira(String(w[w.count - 1 - suf])) == String(rr[rr.count - 1 - suf]) { suf += 1 }
        let mid = String(w[pre..<(w.count - suf)]), midR = String(rr[pre..<(rr.count - suf)])
        var out: [(String, String?)] = []
        if pre > 0 { out.append((String(w[..<pre]), nil)) }
        out.append((mid, midR.isEmpty ? nil : midR))
        if suf > 0 { out.append((String(w[(w.count - suf)...]), nil)) }
        return out
    }
}
