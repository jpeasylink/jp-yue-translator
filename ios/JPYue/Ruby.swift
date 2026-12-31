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
    /// show only the readings given (text that mixes Cantonese and Japanese: no device guesses on the Chinese) (build 35)
    var onlyGiven = false
    /// build 60 (跟讀 scored by Azure): colour of the character at a UTF-16 offset, and characters underlined
    var tint: [Int: UIColor] = [:]
    var underline: Set<Int> = []
    /// build 71: called with the UTF-16 offset of the character tapped
    var onTap: ((Int) -> Void)? = nil

    /// Hiragino Sans: every kanji and kana in Japanese use, in one font
    static func jaFont(_ size: CGFloat) -> UIFont {
        UIFont(name: "HiraginoSans-W3", size: size) ?? UIFont.systemFont(ofSize: size)
    }

    /// room on each side for a reading wider than its kanji at the start or end of a line: the label is this much
    /// wider than the view on both sides, and the text is indented by it, so the reading is drawn, not cut off (build 28)
    private var pad: CGFloat { z * 0.75 }
    /// the size as drawn (larger on an iPad)
    private var z: CGFloat { size * Pad.k }

    final class Box: UIView {
        let label = UILabel()
        var pad: CGFloat = 0
        /// the lines as drawn, and where each starts in the text
        var lines: [(NSAttributedString, Int)] = []
        var onTap: ((Int) -> Void)?
        lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        @objc private func tapped(_ g: UITapGestureRecognizer) {
            guard !lines.isEmpty, bounds.height > 0 else { return }
            let p = g.location(in: self)
            let (s, start) = lines[max(0, min(lines.count - 1, Int(p.y / (bounds.height / CGFloat(lines.count)))))]
            let l = CTLineCreateWithAttributedString(s)
            guard p.x >= 0, let i = (0..<s.length).first(where: { p.x < CTLineGetOffsetForStringIndex(l, $0 + 1, nil) }) else { return }
            onTap?(start + i)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = bounds.insetBy(dx: -pad, dy: 0)
        }
    }

    func makeUIView(context: Context) -> Box {
        let b = Box()
        b.clipsToBounds = false
        let l = b.label
        l.numberOfLines = 0
        l.lineBreakMode = .byWordWrapping
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        b.addSubview(l)
        return b
    }

    final class Coordinator { var width: CGFloat = 0 }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIView(_ b: Box, context: Context) {
        b.pad = pad
        b.onTap = onTap
        if onTap != nil, b.tap.view == nil { b.addGestureRecognizer(b.tap) }
        b.tap.isEnabled = onTap != nil
        let w = context.coordinator.width
        b.label.attributedText = attributed(width: w > 0 ? w : nil, b)
        b.setNeedsLayout()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Box, context: Context) -> CGSize? {
        // asked for its natural size (a tile in a wrapping row, build 40): one line, as wide as the text
        if proposal.width == nil {
            uiView.pad = pad
            uiView.label.attributedText = attributed(width: nil, uiView)
            let s = uiView.label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
            let w = max(1, ceil(s.width) - pad + 2)
            context.coordinator.width = w
            return CGSize(width: w, height: ceil(s.height))
        }
        let w = proposal.width ?? 320
        context.coordinator.width = w
        uiView.pad = pad
        uiView.label.attributedText = attributed(width: w, uiView)
        let s = uiView.label.sizeThatFits(CGSize(width: w + 2 * pad, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }

    /// The lines are broken here, not by the label (build 27): the label would break a line in the middle of
    /// a word with a reading (買取|価格) and then draw no reading over it at all.
    /// A word with a reading is never split; it moves to the next line whole.
    private func attributed(width: CGFloat?, _ box: Box) -> NSAttributedString {
        let anns = onlyGiven ? Furigana.placed(text, rb) : Furigana.annotations(text, rb)
        // taller lines leave room above each line for the readings
        let ps = NSMutableParagraphStyle()
        ps.firstLineHeadIndent = pad
        ps.headIndent = pad
        ps.tailIndent = -pad
        if !anns.isEmpty { ps.minimumLineHeight = z * 1.9 }
        ps.lineBreakMode = .byWordWrapping
        // build 65: Japanese is set in a Japanese font, marked as Japanese. With the system font, iOS (set to Chinese)
        // filled each kanji from whichever Chinese font had it: 経 and 営 came from two different fonts, and Core Text
        // then laid the reading of 経営 out as two pieces with a gap between the kanji. One font for the whole word
        // keeps it in one piece, and Japanese marks (、。「」) take their Japanese shape and place.
        let jaFont = Self.jaFont(z)
        let jaLang = NSAttributedString.Key(kCTLanguageAttributeName as String)
        var base: [NSAttributedString.Key: Any] = [.font: onlyGiven ? UIFont.systemFont(ofSize: z) : jaFont, .foregroundColor: color, .paragraphStyle: ps]
        if !onlyGiven { base[jaLang] = "ja" }
        // pieces that must stay together: a kanji run with its reading, a run of Latin letters or digits, or one character
        // each piece also keeps where it starts in the text (UTF-16), for tint and underline
        var units: [(String, String?, Int)] = []
        var at = 0
        func plain(_ t: String) {
            for c in t {
                if c.isASCII, c.isLetter || c.isNumber, let last = units.last, last.1 == nil,
                   let lc = last.0.last, lc.isASCII, lc.isLetter || lc.isNumber {
                    units[units.count - 1].0.append(c)
                } else { units.append((String(c), nil, at)) }
                at += c.utf16.count
            }
        }
        let ns = text as NSString
        var pos = 0
        for (range, r) in anns {
            plain(ns.substring(with: NSRange(location: pos, length: range.location - pos)))
            at = range.location
            // the reading goes over the kanji only, not over kana in the word (e.g. 食べる → 食 over た)
            for (piece, reading) in Furigana.split(ns.substring(with: range), r) {
                if let reading { units.append((piece, reading, at)); at += piece.utf16.count } else { plain(piece) }
            }
            pos = range.location + range.length
            at = pos
        }
        plain(ns.substring(from: pos))

        // characters that may not start a line: they stay at the end of the line before
        let noStart = Set("、。，．,.！!？?）)」』】〉》・ーぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮ…")
        let maxW = (width ?? .greatestFiniteMagnitude) - 2
        func piece(_ t: String, _ reading: String?, _ off: Int = -1) -> NSAttributedString {
            var base = base
            if let c = tint[off] { base[.foregroundColor] = c }
            if underline.contains(off) { base[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            guard let reading else { return NSAttributedString(string: t, attributes: base) }
            // a reading wider than its kanji (私 わたし) at the start of a line starts at the line's edge, so the kanji
            // lines up with the text below instead of being pushed in (build 51); otherwise it is centred over the kanji
            let align: CTRubyAlignment = reading.count > 2 * t.count ? .lineEdge : .center
            let ruby = CTRubyAnnotationCreateWithAttributes(align, .auto, .before, reading as CFString,
                                                            [kCTRubyAnnotationSizeFactorAttributeName: 0.5] as CFDictionary)
            var a = base
            // a word with a reading is Japanese also inside Cantonese text (MixedText)
            a[.font] = jaFont
            a[jaLang] = "ja"
            a[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = ruby
            return NSAttributedString(string: t, attributes: a)
        }
        func lineWidth(_ line: [(String, String?, Int)]) -> CGFloat {
            let s = NSMutableAttributedString()
            for (t, r, o) in line { s.append(piece(t, r, o)) }
            return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(s), nil, nil, nil))
        }
        // first sort the pieces into lines, measured by Core Text itself (readings included)
        var lines: [[(String, String?, Int)]] = [[]]
        var hard: [Bool] = []          // line ended by a new line in the text
        for u in units {
            if u.0 == "\n" { hard.append(true); lines.append([]); continue }
            if !lines[lines.count - 1].isEmpty, lineWidth(lines[lines.count - 1] + [u]) > maxW {
                if u.0.count == 1 && noStart.contains(u.0.first!) {
                    // 、 or 。 may not start a line: take the piece before it down too
                    if lines[lines.count - 1].count > 1 {
                        let prev = lines[lines.count - 1].removeLast()
                        hard.append(false); lines.append([prev])
                    }
                } else {
                    hard.append(false); lines.append([])
                }
            }
            lines[lines.count - 1].append(u)
        }
        let out = NSMutableAttributedString()
        box.lines = []
        for (n, line) in lines.enumerated() {
            let one = NSMutableAttributedString()
            for (t, r, o) in line { one.append(piece(t, r, o)) }
            box.lines.append((one, line.first?.2 ?? 0))
            if n > 0 { out.append(NSAttributedString(string: hard[n - 1] ? "\n" : "\u{2028}", attributes: base)) }
            out.append(one)
        }
        return out
    }
}
