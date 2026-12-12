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

    // columns right to left like a printed 50-sound table: あ column on the right
    private let kana: [[String]] = [
        ["わ", "ら", "や", "ま", "は", "な", "た", "さ", "か", "あ"],
        ["を", "り", "、", "み", "ひ", "に", "ち", "し", "き", "い"],
        ["ん", "る", "ゆ", "む", "ふ", "ぬ", "つ", "す", "く", "う"],
        ["ー", "れ", "。", "め", "へ", "ね", "て", "せ", "け", "え"],
        ["？", "ろ", "よ", "も", "ほ", "の", "と", "そ", "こ", "お"],
    ]
    private let qwerty = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map(String.init) }

    var body: some View {
        VStack(spacing: 6) {
            if lang == .ja {
                ForEach(kana, id: \.self) { row in
                    HStack(spacing: 4) { ForEach(row, id: \.self) { k in key(k) { text += k } } }
                }
                HStack(spacing: 4) {
                    key("゛゜小", wide: 1.6) { modifyLast() }
                    key("空白", wide: 1.6) { text += "　" }
                    icon("delete.left") { if !text.isEmpty { text.removeLast() } }
                    icon("keyboard.chevron.compact.down") { onHide() }
                    doneKey("完了")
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

    private func key(_ label: String, wide: CGFloat = 1, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: label.count > 2 ? 14 : 19))
                .frame(maxWidth: .infinity).frame(height: 38)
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
                .frame(maxWidth: .infinity).frame(height: 38)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 48)
    }

    private func doneKey(_ label: String) -> some View {
        Button(action: onDone) {
            Text(label).font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: 38)
                .background(accent, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 70)
    }

    /// ゛゜小: turn the last kana into its voiced / half-voiced / small form, cycling
    private func modifyLast() {
        guard let last = text.last else { return }
        let cycles = ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど",
                      "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"]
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
