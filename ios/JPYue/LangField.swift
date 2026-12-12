import SwiftUI
import UIKit

/// A text field that asks iOS for a keyboard in the given language (if that keyboard is added in iPhone settings).
final class LangUITextField: UITextField {
    var lang: Lang = .ja
    override var textInputMode: UITextInputMode? {
        let want: [String]
        switch lang {
        case .ja: want = ["ja"]
        case .yue: want = ["yue", "zh-Hant", "zh-HK", "zh-TW"]
        case .en: want = ["en"]
        }
        let modes = UITextInputMode.activeInputModes
        for p in want {
            if let m = modes.first(where: { ($0.primaryLanguage ?? "").hasPrefix(p) }) { return m }
        }
        return super.textInputMode
    }
}

struct LangField: UIViewRepresentable {
    @Binding var text: String
    var lang: Lang
    var placeholder: String
    @Binding var focused: Bool
    var returnKey: UIReturnKeyType = .send
    var onSubmit: () -> Void

    func makeUIView(context: Context) -> LangUITextField {
        let f = LangUITextField()
        f.lang = lang
        f.delegate = context.coordinator
        f.textColor = .white
        f.font = .preferredFont(forTextStyle: .body)
        f.returnKeyType = returnKey
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: LangUITextField, context: Context) {
        context.coordinator.parent = self
        if f.text != text { f.text = text }
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor(white: 0.45, alpha: 1)])
        if f.lang != lang {
            f.lang = lang
            if f.isFirstResponder { f.reloadInputViews() }
        }
        // only act when SwiftUI changed the focus, not on every redraw
        let c = context.coordinator
        if focused != c.lastFocused {
            c.lastFocused = focused
            let want = focused
            DispatchQueue.main.async {
                if want && !f.isFirstResponder { f.becomeFirstResponder() }
                if !want && f.isFirstResponder { f.resignFirstResponder() }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: LangField
        var lastFocused = false
        init(_ p: LangField) { parent = p }
        @objc func changed(_ f: UITextField) { parent.text = f.text ?? "" }
        func textFieldDidBeginEditing(_ f: UITextField) { lastFocused = true; if !parent.focused { parent.focused = true } }
        func textFieldDidEndEditing(_ f: UITextField) { lastFocused = false; if parent.focused { parent.focused = false } }
        func textFieldShouldReturn(_ f: UITextField) -> Bool { parent.onSubmit(); return false }
    }
}
