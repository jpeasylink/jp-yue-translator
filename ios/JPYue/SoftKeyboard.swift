import SwiftUI

/// A keyboard drawn inside the app, so it can sit in the other person's (upside-down) half, facing them.
/// Japanese copies the iPhone 12-key kana keyboard (tap again to cycle, or flick), with kanji suggestions from Claude.
/// English is a QWERTY keyboard.
struct SoftKeyboard: View {
    let lang: Lang
    @Binding var text: String
    var accent: Color
    var onDone: () -> Void
    var onHide: () -> Void
    var onMic: () -> Void

    /// the Japanese keyboard switched to ABC
    @State private var abc = false
    @State private var shift = false
    @State private var lastKey = ""
    @State private var lastTap = Date.distantPast
    @State private var cycle = 0
    /// text before this point is settled; after it is kana that can still become kanji
    @State private var settled = 0
    @State private var candidates: [String] = []
    @State private var lookup: Task<Void, Never>?

    private let h: CGFloat = 46
    private let gap: CGFloat = 6
    private let keyColor = Color(white: 0.27)
    private let fnColor = Color(white: 0.20)

    private let rows: [[[String]]] = [
        [["あ", "い", "う", "え", "お"], ["か", "き", "く", "け", "こ"], ["さ", "し", "す", "せ", "そ"]],
        [["た", "ち", "つ", "て", "と"], ["な", "に", "ぬ", "ね", "の"], ["は", "ひ", "ふ", "へ", "ほ"]],
        [["ま", "み", "む", "め", "も"], ["や", "（", "ゆ", "）", "よ"], ["ら", "り", "る", "れ", "ろ"]],
    ]
    private let wa = ["わ", "を", "ん", "ー"]
    private let punct = ["、", "。", "？", "！"]
    private let emoji = ["😊", "🙇", "🙏", "👍", "👌", "😂", "❤️", "😢"]
    private let qwerty = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map(String.init) }

    var body: some View {
        VStack(spacing: gap) {
            candidateBar
            if lang == .ja && !abc { kanaPad } else { qwertyPad }
            HStack {
                Button {
                    if lang == .ja { abc.toggle(); lastKey = "" }
                } label: {
                    Image(systemName: "globe").font(.system(size: 24)).foregroundStyle(.white)
                        .frame(width: 50, height: 40)
                }
                .buttonStyle(.plain)
                Spacer()
                Button { onHide() } label: {
                    Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 20)).foregroundStyle(Color(white: 0.6))
                        .frame(width: 50, height: 40)
                }
                .buttonStyle(.plain)
                Spacer()
                Button { onMic() } label: {
                    Image(systemName: "mic").font(.system(size: 24)).foregroundStyle(.white)
                        .frame(width: 50, height: 40)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
        }
        .padding(.horizontal, 4).padding(.top, 6).padding(.bottom, 4)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 22))
        .onAppear { settled = text.count }
    }

    // MARK: 12-key kana, laid out like the iPhone: → ↺ ABC 😀 | kana | ⌫ 空白 ⏎

    private var kanaPad: some View {
        GeometryReader { geo in
            kanaColumns(w: (geo.size.width - gap * 4) / 5)
        }
        .frame(height: h * 4 + gap * 3)
    }

    /// five equal columns, as on the iPhone
    private func kanaColumns(w: CGFloat) -> some View {
        HStack(alignment: .top, spacing: gap) {
            VStack(spacing: gap) {
                fn(Image(systemName: "arrow.right")) { lastKey = "" }
                fn(Image(systemName: "arrow.uturn.backward")) { undoCycle() }
                fn(Text("ABC").font(.system(size: 17))) { abc = true; lastKey = "" }
                fn(Image(systemName: "face.smiling").font(.system(size: 24))) { candidates = emoji; lastKey = "" }
            }
            .frame(width: w)
            VStack(spacing: gap) {
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: gap) { ForEach(0..<3, id: \.self) { c in kanaKey(rows[r][c]) } }
                }
                HStack(spacing: gap) {
                    let mod = canModify
                    keyBox(Text(mod ? "小゛゜" : "^^").font(.system(size: mod ? 15 : 19)), color: keyColor) {
                        if mod { modifyLast() } else { insert("^^") }
                    }
                    kanaKey(wa, label: "わ_")
                    kanaKey(punct, label: "、。?!")
                }
            }
            .frame(width: w * 3 + gap * 2)
            VStack(spacing: gap) {
                fn(Image(systemName: "delete.left")) { backspace() }
                fn(Text("空白").font(.system(size: 16))) { insert("　") }
                Button(action: onDone) {
                    Image(systemName: "return").font(.system(size: 22, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: h * 2 + gap)
                        .background(accent, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .frame(width: w)
        }
    }

    private var qwertyPad: some View {
        VStack(spacing: gap + 4) {
            ForEach(Array(qwerty.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 5) {
                    if i == 2 {
                        fn(Image(systemName: shift ? "shift.fill" : "shift")) { shift.toggle() }.frame(maxWidth: 46)
                    }
                    ForEach(row, id: \.self) { k in
                        let c = shift ? k.uppercased() : k
                        keyBox(Text(c).font(.system(size: 21)), color: keyColor, height: 42) { insert(c); shift = false }
                    }
                    if i == 2 {
                        fn(Image(systemName: "delete.left")) { backspace() }.frame(maxWidth: 46)
                    }
                }
                .padding(.horizontal, i == 1 ? 16 : 0)
            }
            HStack(spacing: 5) {
                if lang == .ja {
                    fn(Text("あいう").font(.system(size: 15))) { abc = false }.frame(maxWidth: 70)
                }
                keyBox(Text(",").font(.system(size: 20)), color: keyColor, height: 42) { insert(",") }.frame(maxWidth: 40)
                keyBox(Text("space").font(.system(size: 16)), color: keyColor, height: 42) { insert(" ") }
                keyBox(Text(".").font(.system(size: 20)), color: keyColor, height: 42) { insert(".") }.frame(maxWidth: 40)
                keyBox(Text("?").font(.system(size: 20)), color: keyColor, height: 42) { insert("?") }.frame(maxWidth: 40)
                Button(action: onDone) {
                    Image(systemName: "return").font(.system(size: 20, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(accent, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 80)
            }
        }
    }

    // MARK: keys

    private func keyBox<L: View>(_ label: L, color: Color, height: CGFloat? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity).frame(height: height ?? h)
                .background(color, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func fn<L: View>(_ label: L, _ action: @escaping () -> Void) -> some View {
        keyBox(label.font(.system(size: 20)), color: fnColor, action)
    }

    /// one 12-key kana key: tap (again) cycles through its row, a flick picks directly (← ↑ → ↓)
    private func kanaKey(_ set: [String], label: String? = nil) -> some View {
        Text(label ?? set[0])
            .font(.system(size: label == nil ? 24 : 20))
            .frame(maxWidth: .infinity).frame(height: h)
            .background(keyColor, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                let dx = g.translation.width, dy = g.translation.height
                if max(abs(dx), abs(dy)) < 18 {
                    tapKana(set)
                } else {
                    let i = abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4)
                    if i < set.count { insert(set[i]) }
                }
            })
    }

    // MARK: typing

    private func tapKana(_ set: [String]) {
        let k = set[0]
        if k == lastKey, Date().timeIntervalSince(lastTap) < 1.2, let l = text.last, set.contains(String(l)) {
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

    /// ↺: step back in the current cycle
    private func undoCycle() {
        guard !lastKey.isEmpty, let set = (rows.flatMap { $0 } + [wa, punct]).first(where: { $0[0] == lastKey }),
              let l = text.last, set.contains(String(l)) else { return }
        cycle = (cycle - 1 + set.count) % set.count
        text.removeLast()
        text += set[cycle]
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

    private static let modCycles = ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど",
                                    "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"]

    private var canModify: Bool {
        guard let l = text.last else { return false }
        return Self.modCycles.contains { $0.contains(l) }
    }

    /// 小゛゜: turn the last kana into its voiced / half-voiced / small form, cycling
    private func modifyLast() {
        lastKey = ""
        defer { pendingChanged() }
        guard let last = text.last else { return }
        for c in Self.modCycles {
            let a = Array(c)
            if let i = a.firstIndex(of: last) {
                text.removeLast()
                text.append(a[(i + 1) % a.count])
                return
            }
        }
    }

    // MARK: kanji suggestions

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
            list.append(p.applyingTransform(.hiraganaToKatakana, reverse: false) ?? p)
            var seen = Set<String>()
            candidates = list.filter { $0 != p && seen.insert($0).inserted }.prefix(6).map { $0 }
        }
    }

    private func choose(_ c: String) {
        if emoji.contains(c) {
            text += c
        } else {
            text = String(text.prefix(settled)) + c
        }
        settled = text.count
        candidates = []
        lastKey = ""
    }

    private var candidateBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if candidates.isEmpty {
                    Text(pending.isEmpty ? " " : "…").foregroundStyle(Color(white: 0.5))
                }
                ForEach(candidates, id: \.self) { c in
                    Button { choose(c) } label: {
                        Text(c).font(.system(size: 20)).foregroundStyle(.white).padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 36)
    }
}
