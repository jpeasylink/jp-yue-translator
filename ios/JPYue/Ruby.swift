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
        // taller lines leave room above each line for the readings
        let ps = NSMutableParagraphStyle()
        if !(rb ?? []).isEmpty { ps.minimumLineHeight = size * 1.9 }
        ps.lineBreakMode = .byCharWrapping
        let base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: ps]
        let out = NSMutableAttributedString()
        let ns = text as NSString
        var pos = 0
        for pair in rb ?? [] {
            guard pair.count == 2 else { continue }
            let w = pair[0], r = pair[1]
            guard !w.isEmpty, !r.isEmpty, w != r, w.range(of: "\\p{Han}", options: .regularExpression) != nil else { continue }
            let found = ns.range(of: w, options: [], range: NSRange(location: pos, length: ns.length - pos))
            guard found.location != NSNotFound else { continue }
            out.append(NSAttributedString(string: ns.substring(with: NSRange(location: pos, length: found.location - pos)), attributes: base))
            // the reading goes over the kanji only, not over kana in the word (e.g. 食べる → 食 over た)
            for (piece, reading) in Self.split(w, r) {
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
            pos = found.location + found.length
        }
        out.append(NSAttributedString(string: ns.substring(from: pos), attributes: base))
        return out
    }

    private static func isKanji(_ c: Character) -> Bool {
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
