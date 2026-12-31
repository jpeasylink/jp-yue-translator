import SwiftUI

// MARK: 模型 (build 68): 語音對話練習 and 日文朋友 each pick their own AI model, apart from 「翻譯模型」 in 設定,
// and every reply says which one wrote it, so they can be compared. The server only takes models in its prices.js.

enum ChatModel {
    static let learnKey = "learnModel", friendKey = "friendModel"
    /// the first is used until one is picked
    static let learn = ["claude-opus-5-5", "claude-sonnet-5-6"]
    static let friend = ["claude-sonnet-5-6", "claude-haiku-5-5"]

    static func current(_ key: String, _ choices: [String]) -> String {
        let s = UserDefaults.standard.string(forKey: key) ?? ""
        return choices.contains(s) ? s : choices[0]
    }
    /// "claude-sonnet-5-6" → "Sonnet 5.6"
    static func name(_ id: String) -> String {
        let p = id.split(separator: "-").dropFirst()
        return (p.first?.capitalized ?? id) + " " + p.dropFirst().joined(separator: ".")
    }
}

/// a thin bar under the title: the model in use; can be changed in the middle of a chat, from the next reply on
struct ChatModelBar: View {
    let choices: [String]
    @AppStorage private var id: String

    init(key: String, choices: [String]) {
        self.choices = choices
        _id = AppStorage(wrappedValue: choices[0], key)
    }
    var body: some View {
        HStack(spacing: 10) {
            Text(L("AI 模型")).font(.footnote).foregroundStyle(Theme.muted)
            Picker(L("AI 模型"), selection: $id) {
                ForEach(choices, id: \.self) { Text(ChatModel.name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .readable()
        .background(Theme.bg)
    }
}

/// who wrote this reply
struct ChatModelTag: View {
    let id: String?
    var body: some View {
        if let id { Text(ChatModel.name(id)).font(.caption2).foregroundStyle(Theme.muted) }
    }
}
