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
        // word wrapping follows Japanese line-break rules (no 、 or 。 at the start of a line);
        // char wrapping broke lines in the middle of a word with a reading, and the reading was then not drawn (build 27)
        l.lineBreakMode = .byWordWrapping
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    final class Coordinator { var width: CGFloat = 0 }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIView(_ l: UILabel, context: Context) {
        let w = context.coordinator.width
        l.attributedText = attributed(width: w > 0 ? w : nil)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        context.coordinator.width = w
        uiView.attributedText = attributed(width: w)
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }

    /// The lines are broken here, not by the label (build 27): the label would break a line in the middle of
    /// a word with a reading (買取|価格) and then draw no reading over it at all.
    /// A word with a reading is never split; it moves to the next line whole.
    private func attributed(width: CGFloat?) -> NSAttributedString {
        let anns = Furigana.annotations(text, rb)
        // taller lines leave room above each line for the readings
        let ps = NSMutableParagraphStyle()
        if !anns.isEmpty { ps.minimumLineHeight = size * 1.9 }
        ps.lineBreakMode = .byWordWrapping
        let base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: ps]
        // pieces that must stay together: a kanji run with its reading, a run of Latin letters or digits, or one character
        var units: [(String, String?)] = []
        func plain(_ t: String) {
            for c in t {
                if c.isASCII, c.isLetter || c.isNumber, let last = units.last, last.1 == nil,
                   let lc = last.0.last, lc.isASCII, lc.isLetter || lc.isNumber {
                    units[units.count - 1].0.append(c)
                } else { units.append((String(c), nil)) }
            }
        }
        let ns = text as NSString
        var pos = 0
        for (range, r) in anns {
            plain(ns.substring(with: NSRange(location: pos, length: range.location - pos)))
            // the reading goes over the kanji only, not over kana in the word (e.g. 食べる → 食 over た)
            for (piece, reading) in Furigana.split(ns.substring(with: range), r) {
                if let reading { units.append((piece, reading)) } else { plain(piece) }
            }
            pos = range.location + range.length
        }
        plain(ns.substring(from: pos))

        // characters that may not start a line: they stay at the end of the line before
        let noStart = Set("、。，．,.！!？?）)」』】〉》・ーぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮ…")
        let maxW = (width ?? .greatestFiniteMagnitude) - 2
        let out = NSMutableAttributedString()
        // the line being filled, measured by Core Text itself (readings included)
        let line = NSMutableAttributedString()
        var last: (Int, NSAttributedString)? = nil   // where the last piece starts in out
        func lineWidth(_ s: NSAttributedString) -> CGFloat {
            CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(s), nil, nil, nil))
        }
        for (t, reading) in units {
            let piece: NSAttributedString
            if let reading {
                let ruby = CTRubyAnnotationCreateWithAttributes(.center, .auto, .before, reading as CFString,
                                                                [kCTRubyAnnotationSizeFactorAttributeName: 0.5] as CFDictionary)
                var a = base
                a[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = ruby
                piece = NSAttributedString(string: t, attributes: a)
            } else {
                piece = NSAttributedString(string: t, attributes: base)
            }
            if t == "\n" { out.append(piece); line.setAttributedString(NSAttributedString()); last = nil; continue }
            if line.length > 0 {
                let tryLine = NSMutableAttributedString(attributedString: line)
                tryLine.append(piece)
                if lineWidth(tryLine) > maxW {
                    if t.count == 1 && noStart.contains(t.first!) {
                        // 、 or 。 may not start a line: take the piece before it down too
                        if let (at, prev) = last, at > 0, prev.length < line.length {
                            out.insert(NSAttributedString(string: "\u{2028}", attributes: base), at: at)
                            line.setAttributedString(prev)
                        }
                    } else {
                        out.append(NSAttributedString(string: "\u{2028}", attributes: base))
                        line.setAttributedString(NSAttributedString())
                    }
                }
            }
            last = (out.length, piece)
            line.append(piece)
            out.append(piece)
        }
        return out
    }
}
