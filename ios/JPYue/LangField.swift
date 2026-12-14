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
        f.inputAccessoryView = KeyboardBar.make(lang: lang)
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

/// a bar above the keyboard with a 完成 button that closes it (build 24)
enum KeyboardBar {
    static func make(lang: Lang) -> UIToolbar {
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        bar.sizeToFit()
        let title = lang.t("閉じる", "完成", "Done")
        let done = UIBarButtonItem(title: title, primaryAction: UIAction { _ in UIApplication.shared.hideKeyboard() })
        done.style = .done
        bar.items = [UIBarButtonItem(systemItem: .flexibleSpace), done]
        return bar
    }
}

extension UIApplication {
    func hideKeyboard() { sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

extension View {
    /// a 完成 button above the keyboard for SwiftUI text fields in this screen (use once per screen)
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { UIApplication.shared.hideKeyboard() }.fontWeight(.semibold)
            }
        }
    }
}
