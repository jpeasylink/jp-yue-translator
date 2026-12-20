import Foundation

// MARK: 跟讀練習 (build 51) — one scoring and one set of wording for 課程, 會話準備 and 學日文

enum Shadow {
    /// hiragana reading of Japanese text: kanji words through the system tokenizer, katakana as hiragana,
    /// punctuation and spaces dropped — so 「何ですか」 and 「なんですか」 compare as the same
    static func kana(_ s: String) -> String {
        let cf = s as CFString
        let n = CFStringGetLength(cf)
        guard n > 0 else { return "" }
        let tok = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, n), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale)
        let ns = s as NSString
        var out = ""
        var at = 0
        while CFStringTokenizerAdvanceToNextToken(tok) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tok)
            if r.location > at { out += ns.substring(with: NSRange(location: at, length: r.location - at)) }
            let w = ns.substring(with: NSRange(location: r.location, length: r.length))
            if w.range(of: "\\p{Han}", options: .regularExpression) != nil,
               let latin = CFStringTokenizerCopyCurrentTokenAttribute(tok, kCFStringTokenizerAttributeLatinTranscription) as? String {
                let m = NSMutableString(string: latin)
                CFStringTransform(m, nil, kCFStringTransformLatinHiragana, false)
                out += m as String
            } else {
                out += w
            }
            at = r.location + r.length
        }
        if at < ns.length { out += ns.substring(from: at) }
        return Prep.norm(out).map(String.init).joined()
    }

    /// the reading of a target line: the readings the course or the AI gave first (they know 何 is なん here),
    /// then the tokenizer for anything left
    static func targetKana(_ ja: String, readings: [[String]]?) -> String {
        var t = ja
        var from = t.startIndex
        for p in readings ?? [] where p.count == 2 && !p[0].isEmpty && !p[1].isEmpty {
            if let r = t.range(of: p[0], range: from..<t.endIndex) {
                t.replaceSubrange(r, with: p[1])
                from = t.index(r.lowerBound, offsetBy: p[1].count, limitedBy: t.endIndex) ?? t.endIndex
            }
        }
        return kana(t)
    }

    /// 0...100: how close what was heard is to the line, compared by reading (and as written, whichever is closer).
    /// A two-person example (「それは何ですか。——これは名刺です。」) also counts when just one side of it is said.
    static func score(said: String, ja: String, readings: [[String]]?) -> Int {
        let parts = ja.components(separatedBy: "——").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard parts.count > 1 else { return score1(said: said, ja: ja, readings: readings) }
        return ([ja] + parts).map { score1(said: said, ja: $0, readings: readings) }.max() ?? 0
    }

    private static func score1(said: String, ja: String, readings: [[String]]?) -> Int {
        let target = Array(targetKana(ja, readings: readings))
        guard !target.isEmpty, !kana(said).isEmpty else { return 0 }
        // what was heard, read by the tokenizer, and with the line's own readings (私 heard as written is わたし here, not わたくし)
        var best = Prep.similarity(said: said, ja: ja, readings: readings)
        for h in [kana(said), targetKana(said, readings: readings)].map(Array.init) where !h.isEmpty {
            best = max(best, 1 - Double(Prep.lev(h, target)) / Double(max(h.count, target.count)))
        }
        return Int((max(0, best) * 100).rounded())
    }

    static func feedback(_ pc: Int) -> String {
        pc >= 85 ? L("準確度 \(pc)%・發音準確")
            : pc >= 65 ? L("準確度 \(pc)%・接近，可以再練一次")
            : L("準確度 \(pc)%・建議再聽一次後重試")
    }

    /// what to show after one try
    static func result(said: String, ja: String, readings: [[String]]?) -> String {
        let s = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return L("聽唔到，再試一次。") }
        return feedback(score(said: s, ja: ja, readings: readings)) + "\n" + L("聽到：\(s)")
    }

    static func button(_ on: Bool) -> String { on ? L("講完") : L("跟讀練習") }
    static func icon(_ on: Bool) -> String { on ? "stop.fill" : "mic" }
    static var listening: String { L("聽緊，講完成句會自動停") }
}
