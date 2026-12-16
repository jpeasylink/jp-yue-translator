import Foundation

/// Furigana (hiragana readings over kanji). Since build 26 the AI does all of it:
/// 1. it copies the Japanese with each reading in brackets after its kanji (車検証[しゃけんしょう]を見[み]せて),
/// 2. kanji it still missed go back to the AI once, on their own,
/// 3. only what is missing after that (or offline) is read with iOS's own Japanese dictionary, when shown.
/// Readings are kept as [word, reading] pairs and placed on the real text, so the AI never changes the Japanese shown.
enum Furigana {
    /// the instruction for step 1
    static let inlineRule = "after every run of kanji put its hiragana reading in square brackets, e.g. 車検証[しゃけんしょう]を見[み]せていただけますか？ Only kanji get a reading: none for kana, and none for numbers or Latin letters (2018年式 → 2018年式[ねんしき], 5万 → 5万[まん]). Every kanji must have one."

    /// "車検証[しゃけんしょう]を見[み]せて" → "車検証を見せて" and [["車検証","しゃけんしょう"],["見","み"]]
    static func parse(_ s: String) -> (text: String, pairs: [[String]]) {
        var out: [Character] = []
        var pairs: [[String]] = []
        var lastEnd = 0
        let cs = Array(s)
        var i = 0
        while i < cs.count {
            let c = cs[i]
            if c == "[" || c == "［", let close = cs[(i + 1)...].firstIndex(where: { $0 == "]" || $0 == "］" }) {
                let reading = hira(String(cs[(i + 1)..<close])).trimmingCharacters(in: .whitespaces)
                // the word is the kanji run just before, with any kana the AI put between it and the bracket (見せ[みせ])
                var k = out.count
                while k > lastEnd, isKana(out[k - 1]) { k -= 1 }
                let kanaStart = k
                while k > lastEnd, isKanji(out[k - 1]) { k -= 1 }
                // right after a number or letters (2018年式[にせんじゅうはちねんしき]) the reading may cover them too:
                // leave it out, and step 2 asks for the kanji alone
                // (a reading up to 2 kana per kanji is taken as the kanji's own: 5万[まん], 2018年式[ねんしき])
                let afterNumber = k > 0 && (out[k - 1].isNumber || out[k - 1].isASCII && out[k - 1].isLetter)
                    && reading.count > 2 * (kanaStart - k)
                if k < kanaStart, !afterNumber, !reading.isEmpty, reading.allSatisfy(isKana) {
                    pairs.append([String(out[k...]), reading])
                    lastEnd = out.count
                }
                i = close + 1
                continue
            }
            out.append(c)
            i += 1
        }
        return (String(out), pairs)
    }

    /// where the AI's readings go on the text: each word in order, skipping any the text does not have
    static func placed(_ text: String, _ rb: [[String]]?) -> [(NSRange, String)] {
        let ns = text as NSString
        var anns: [(NSRange, String)] = []
        var pos = 0
        for pair in rb ?? [] {
            guard pair.count == 2 else { continue }
            let w = pair[0], r = pair[1]
            guard !w.isEmpty, !r.isEmpty, w != r, w.contains(where: isKanji) else { continue }
            // a word with digits or letters in it (2018年式): its reading also covers them, so it can't go on the kanji
            guard w.allSatisfy({ isKanji($0) || isKana($0) }) else { continue }
            let found = ns.range(of: w, options: [], range: NSRange(location: pos, length: ns.length - pos))
            guard found.location != NSNotFound else { continue }
            anns.append((found, r))
            pos = found.location + found.length
        }
        return anns
    }

    /// kanji in the text that the readings don't cover, as runs with where they are
    static func missing(_ text: String, _ rb: [[String]]?) -> [(NSRange, String)] {
        let ns = text as NSString
        let covered = placed(text, rb).map { $0.0 }
        var out: [(NSRange, String)] = []
        var start = -1, i = 0
        func close() {
            if start >= 0 { let r = NSRange(location: start, length: i - start); out.append((r, ns.substring(with: r))); start = -1 }
        }
        for c in text {
            let n = c.utf16.count
            if isKanji(c), !covered.contains(where: { NSLocationInRange(i, $0) }) {
                if start < 0 { start = i }
            } else { close() }
            i += n
        }
        close()
        return out
    }

    /// add readings for missing runs, keeping the pairs in text order
    static func merge(_ text: String, _ rb: [[String]]?, _ more: [[String]]) -> [[String]] {
        let ns = text as NSString
        var anns = placed(text, rb)
        for pair in more where pair.count == 2 {
            let w = pair[0], r = hira(pair[1])
            guard w.contains(where: isKanji), w.allSatisfy({ isKanji($0) || isKana($0) }), !r.isEmpty, r.allSatisfy(isKana) else { continue }
            var from = 0
            while from < ns.length {
                let f = ns.range(of: w, options: [], range: NSRange(location: from, length: ns.length - from))
                if f.location == NSNotFound { break }
                if !anns.contains(where: { NSIntersectionRange($0.0, f).length > 0 }) { anns.append((f, r)); break }
                from = f.location + 1
            }
        }
        return anns.sorted { $0.0.location < $1.0.location }.map { [ns.substring(with: $0.0), $0.1] }
    }

    /// step 2: one more AI call for the kanji still without a reading, for several sentences at once.
    /// Returns the new pairs for each sentence (the same as given when nothing was missing or the call failed).
    static func complete(_ items: [(text: String, rb: [[String]])],
                         ask: (String) async throws -> String = { try await Claude.stream($0, model: "claude-haiku-5-5", onText: { _ in }) }) async -> [[[String]]] {
        var result = items.map { $0.rb }
        let gaps = items.enumerated().compactMap { (n, it) -> (Int, [String])? in
            let m = missing(it.text, it.rb).map { $0.1 }
            return m.isEmpty ? nil : (n, m)
        }
        #if DEBUG
        for (n, it) in items.enumerated() { print("[furigana] 1 AI inline: \(it.text) → \(it.rb)") ; _ = n }
        #endif
        guard !gaps.isEmpty else { return result }
        var p = "Give the hiragana reading of each listed kanji word, as it is read in its Japanese sentence.\n"
        for (n, words) in gaps {
            p += "\n\(n + 1). Sentence: \(items[n].text)\n   Words: \(words.joined(separator: "、"))\n"
        }
        p += "\nReply with ONLY a JSON object: for each number, a list of [word exactly as listed, reading in hiragana]. "
        p += "If a listed word is only part of a longer word, give the reading of just the listed part. Example: {\"1\": [[\"車検証\",\"しゃけんしょう\"]]}"
        guard let raw = try? await ask(p),
              let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
              let j = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any] else {
            #if DEBUG
            print("[furigana] 2 AI call failed; 3 device dictionary will fill \(gaps.map { $0.1 })")
            #endif
            return result
        }
        for (n, _) in gaps {
            guard let more = j["\(n + 1)"] as? [[String]] else { continue }
            result[n] = merge(items[n].text, items[n].rb, more)
        }
        #if DEBUG
        for (n, words) in gaps {
            print("[furigana] 2 AI asked again for \(words) → \(j["\(n + 1)"] ?? "nothing")")
            let left = missing(items[n].text, result[n]).map { $0.1 }
            if !left.isEmpty { print("[furigana] 3 device dictionary will fill \(left)") }
        }
        #endif
        return result
    }

    /// where each reading goes: Claude's [word, reading] pairs first, then any kanji they missed,
    /// read on the device (build 25: Claude sometimes leaves words out)
    static func annotations(_ text: String, _ rb: [[String]]?) -> [(NSRange, String)] {
        let ns = text as NSString
        var anns = placed(text, rb)
        // nil = the AI hasn't answered yet (or readings are off in settings): show none rather than the device's guess
        guard rb != nil else { return [] }
        if rb!.isEmpty && !UserDefaults.standard.flag(K.extras, true) { return [] }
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

    static func hira(_ s: String) -> String {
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
