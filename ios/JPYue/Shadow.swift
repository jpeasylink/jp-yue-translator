import Foundation
import SwiftUI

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

    static func button(_ on: Bool, again: Bool = false) -> String { on ? L("錄音中・講完撳呢度") : again ? L("再讀一次") : L("跟讀練習") }
    static func icon(_ on: Bool) -> String { on ? "stop.fill" : "mic" }
    /// build 61: recording goes on until the user taps; show the time and what was heard so far
    @MainActor static func status(_ mic: PrepMic) -> String {
        let t = L("錄音中 \(mic.seconds) 秒（最長 \(mic.limit) 秒），講完撳黃色掣")
        return mic.live.isEmpty ? t : t + "\n" + L("聽到：\(mic.live)")
    }
}

// MARK: build 60 — one try, scored by Azure when a key is set, else (or when Azure fails) the old way

struct ShadowOutcome {
    /// the old result text, always there (fallback)
    var text: String
    var azure: PronResult?
    /// why Azure was not used (shown above the old result)
    var note: String = ""
}

extension Shadow {
    @MainActor
    static func assess(said: String, wav: Data?, ja: String, readings: [[String]]?) async -> ShadowOutcome {
        let old = result(said: said, ja: ja, readings: readings)
        #if DEBUG
        // simulator test without a key or mic: AZURE_STUB = path of a saved Azure answer
        if let p = ProcessInfo.processInfo.environment["AZURE_STUB"], let d = FileManager.default.contents(atPath: p) {
            do { return ShadowOutcome(text: old, azure: try AzurePron.parse(d)) }
            catch { return ShadowOutcome(text: old, note: AzurePron.message(error)) }
        }
        #endif
        guard AzurePron.available else { return ShadowOutcome(text: old) }
        guard let wav, wav.count > 44 + 3200 else { return ShadowOutcome(text: old, note: L("錄音太短，Azure 評唔到")) }
        let ref = ja.components(separatedBy: "——").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "、")
        do { return ShadowOutcome(text: old, azure: try await AzurePron.assess(wav: wav, reference: ref)) }
        catch {
            let m = AzurePron.message(error)
            return ShadowOutcome(text: old, note: m.isEmpty ? "" : m + L("，改用舊方法評分。"))
        }
    }

    /// where each Azure word sits in the line (UTF-16 offsets), in order; words not found are left out
    static func place(_ words: [PronWord], in text: String) -> [(NSRange, PronWord)] {
        let ns = text as NSString
        var at = 0
        var out: [(NSRange, PronWord)] = []
        for w in words where w.error != "Insertion" && !w.text.isEmpty {
            let r = ns.range(of: w.text, options: [.caseInsensitive, .widthInsensitive], range: NSRange(location: at, length: ns.length - at))
            if r.location != NSNotFound { out.append((r, w)); at = r.location + r.length }
        }
        return out
    }

    static func color(_ w: PronWord) -> UIColor {
        if w.error == "Omission" { return UIColor(white: 0.55, alpha: 1) }
        if w.error == "Mispronunciation" || w.accuracy < 60 { return UIColor(red: 1, green: 0.36, blue: 0.36, alpha: 1) }
        if w.accuracy < 80 { return UIColor(red: 1, green: 0.66, blue: 0.2, alpha: 1) }
        return .white
    }
}


/// what one try shows: Azure's scores and the line with each word coloured, or the old result
struct ShadowResultView: View {
    let o: ShadowOutcome
    let ja: String
    let readings: [[String]]?
    var size: CGFloat = 19

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !o.note.isEmpty { Text(o.note).font(.footnote).foregroundStyle(Theme.warn) }
            if let a = o.azure {
                let pc = Int(a.pron.rounded())
                Text(L("發音總分 \(pc)")).font(.subheadline.weight(.semibold))
                    .foregroundStyle(pc >= 80 ? Color.green : pc >= 60 ? Color.orange : Color.red)
                Text(L("準確度 \(Int(a.accuracy.rounded()))・流暢度 \(Int(a.fluency.rounded()))・完整度 \(Int(a.completeness.rounded()))"))
                    .font(.footnote).foregroundStyle(.white)
                let placed = Shadow.place(a.words, in: ja)
                var tint: [Int: UIColor] = [:]
                var under: Set<Int> = []
                let _ = placed.forEach { (r, w) in
                    for i in r.location..<(r.location + r.length) {
                        tint[i] = Shadow.color(w)
                        if w.error == "Omission" { under.insert(i) }
                    }
                }
                RubyText(text: ja, rb: readings, size: size, color: .white, tint: tint, underline: under)
                let bad = a.words.filter { $0.error == "Mispronunciation" || ($0.error == "None" && $0.accuracy < 60) }.map(\.text)
                let missed = a.words.filter { $0.error == "Omission" }.map(\.text)
                let extra = a.words.filter { $0.error == "Insertion" }.map(\.text)
                if !bad.isEmpty { Text(L("讀得唔準：\(bad.joined(separator: "、"))")).font(.footnote).foregroundStyle(Color(Shadow.color(PronWord(text: "", accuracy: 0, error: "Mispronunciation")))) }
                if !missed.isEmpty { Text(L("讀漏咗：\(missed.joined(separator: "、"))")).font(.footnote).foregroundStyle(Theme.muted) }
                if !extra.isEmpty { Text(L("多讀咗：\(extra.joined(separator: "、"))")).font(.footnote).foregroundStyle(Theme.muted) }
                Text(L("紅色：讀錯或者唔清楚　橙色：接近　灰色加底線：讀漏")).font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text(o.text).font(.footnote).foregroundStyle(.white)
            }
        }
    }
}
