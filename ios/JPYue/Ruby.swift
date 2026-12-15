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
        let anns = Furigana.annotations(text, rb)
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
            for (piece, reading) in Furigana.split(ns.substring(with: range), r) {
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
}
