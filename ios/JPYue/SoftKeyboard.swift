import SwiftUI

/// A keyboard drawn inside the app, so it can sit in the other person's (upside-down) half, facing them.
/// Japanese: a 50-sound kana table (no kanji conversion: kana translates fine). English: QWERTY.
struct SoftKeyboard: View {
    let lang: Lang
    @Binding var text: String
    var accent: Color
    var onDone: () -> Void
    var onHide: () -> Void
    @State private var shift = false

    /// 12-key flick layout like the iPhone Japanese keyboard: tap again to cycle, or flick ← ↑ → ↓
    private let flick: [[[String]]] = [
        [["あ", "い", "う", "え", "お"], ["か", "き", "く", "け", "こ"], ["さ", "し", "す", "せ", "そ"]],
        [["た", "ち", "つ", "て", "と"], ["な", "に", "ぬ", "ね", "の"], ["は", "ひ", "ふ", "へ", "ほ"]],
        [["ま", "み", "む", "め", "も"], ["や", "（", "ゆ", "）", "よ"], ["ら", "り", "る", "れ", "ろ"]],
    ]
    private let bottom: [[String]] = [["わ", "を", "ん", "ー", "〜"], ["、", "。", "？", "！", "…"]]
    @State private var lastKey = ""
    @State private var lastTap = Date.distantPast
    @State private var cycle = 0
    /// text before this point is settled; after it is kana that can still become kanji
    @State private var settled = 0
    @State private var candidates: [String] = []
    @State private var lookup: Task<Void, Never>?

    private let qwerty = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map(String.init) }

    var body: some View {
        VStack(spacing: 6) {
            if lang == .ja {
                candidateBar
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { c in kanaKey(flick[r][c]) }
                        if r == 0 { icon("delete.left") { backspace() }.frame(maxWidth: 64) }
                        if r == 1 { key("空白") { insert("　") }.frame(maxWidth: 64) }
                        if r == 2 { doneKey("完了").frame(maxWidth: 64) }
                    }
                }
                HStack(spacing: 5) {
                    key("小゛゜") { modifyLast() }
                    kanaKey(bottom[0])
                    kanaKey(bottom[1])
                    icon("keyboard.chevron.compact.down") { onHide() }.frame(maxWidth: 64)
                }
            } else {
                ForEach(Array(qwerty.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 4) {
                        if i == 2 { icon(shift ? "shift.fill" : "shift") { shift.toggle() } }
                        ForEach(row, id: \.self) { k in
                            let c = shift ? k.uppercased() : k
                            key(c) { text += c; shift = false }
                        }
                        if i == 2 { icon("delete.left") { if !text.isEmpty { text.removeLast() } } }
                    }
                }
                HStack(spacing: 4) {
                    key(",") { text += "," }
                    key("'") { text += "'" }
                    key("space", wide: 3.5) { text += " " }
                    key(".") { text += "." }
                    key("?") { text += "?" }
                    icon("keyboard.chevron.compact.down") { onHide() }
                    doneKey("Done")
                }
            }
        }
        .padding(.vertical, 6)
    }

    /// one 12-key kana key: tap (again) cycles through its row, a flick picks directly
    private func kanaKey(_ set: [String]) -> some View {
        Text(set[0])
            .font(.system(size: 21))
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(.white)
            .overlay(alignment: .top) {
                Text(set[2]).font(.system(size: 8)).foregroundStyle(Theme.faint).padding(.top, 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                let dx = g.translation.width, dy = g.translation.height
                if max(abs(dx), abs(dy)) < 18 {
                    tapKana(set)
                } else {
                    let i = abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4)
                    insert(set[i])
                }
            })
    }

    private func tapKana(_ set: [String]) {
        let k = set[0]
        if k == lastKey, Date().timeIntervalSince(lastTap) < 1.0, let l = text.last, set.contains(String(l)) {
            cycle = (cycle + 1) % set.count
            text.removeLast()
            text += set[cycle]
        } else {
            cycle = 0
            text += k
        }
        lastKey = k
        lastTap = Date()
        pendingChanged()
    }

    private func insert(_ s: String) {
        lastKey = ""
        text += s
        pendingChanged()
    }

    private func backspace() {
        lastKey = ""
        guard !text.isEmpty else { return }
        text.removeLast()
        settled = min(settled, text.count)
        pendingChanged()
    }

    private var pending: String { text.count > settled ? String(text.dropFirst(settled)) : "" }

    /// ask Claude for kanji spellings of the kana typed since the last choice
    private func pendingChanged() {
        lookup?.cancel()
        let p = pending
        guard p.range(of: "\\p{Hiragana}", options: .regularExpression) != nil else { candidates = []; return }
        let before = String(text.prefix(settled)).suffix(30)
        lookup = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let prompt = """
            Japanese kana-to-kanji conversion, like a phone keyboard. Text already written before it: "\(before)"
            Kana typed: \(p)
            Give up to 5 likely ways to write the kana typed (normal Japanese with kanji where usual), most likely first, one per line, nothing else.
            """
            let r = (try? await Claude.stream(prompt, model: "claude-haiku-5-5", onText: { _ in })) ?? ""
            guard !Task.isCancelled, pending == p else { return }
            var list = r.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0.count <= p.count * 2 + 4 }
            let kata = p.applyingTransform(.hiraganaToKatakana, reverse: false) ?? p
            list += [kata]
            var seen = Set<String>()
            candidates = list.filter { $0 != p && seen.insert($0).inserted }.prefix(6).map { $0 }
        }
    }

    private func choose(_ c: String) {
        text = String(text.prefix(settled)) + c
        settled = text.count
        candidates = []
        lastKey = ""
    }

    private var candidateBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if candidates.isEmpty {
                    Text(pending.isEmpty ? " " : "…").foregroundStyle(Theme.faint).frame(height: 34)
                }
                ForEach(candidates, id: \.self) { c in
                    Button { choose(c) } label: {
                        Text(c).font(.system(size: 18)).padding(.horizontal, 12).frame(height: 34)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(height: 34)
        .onAppear { settled = text.count }
    }

    private func key(_ label: String, wide: CGFloat = 1, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: label.count > 2 ? 14 : 19))
                .frame(maxWidth: .infinity).frame(height: lang == .ja ? 44 : 38)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .layoutPriority(Double(wide))
        .frame(minWidth: 0)
        .frame(maxWidth: wide == 1 ? .infinity : 60 * wide)
    }

    private func icon(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 16))
                .frame(maxWidth: .infinity).frame(height: lang == .ja ? 44 : 38)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 48)
    }

    private func doneKey(_ label: String) -> some View {
        Button(action: onDone) {
            Text(label).font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: lang == .ja ? 44 : 38)
                .background(accent, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 70)
    }

    /// ゛゜小: turn the last kana into its voiced / half-voiced / small form, cycling
    private func modifyLast() {
        lastKey = ""
        defer { pendingChanged() }
        guard let last = text.last else { return }
        let cycles = ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど",
                      "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "あぁ", "ーー", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"]
        for c in cycles {
            let a = Array(c)
            if let i = a.firstIndex(of: last) {
                text.removeLast()
                text.append(a[(i + 1) % a.count])
                return
            }
        }
    }
}
