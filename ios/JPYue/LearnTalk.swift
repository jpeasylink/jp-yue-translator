import SwiftUI

// MARK: 語音對話練習, kept (build 80): every conversation is saved as it goes, one file each, and can be opened again
// and carried on. New fields must be Optional, or files from before them no longer open.

struct LearnTalk: Codable, Identifiable, Equatable {
    var id = UUID()
    var topic: String
    /// LearnLevel; the conversation goes on at the level it was begun at
    var level: String
    var began = Date()
    var last = Date()
    var turns: [LearnTurn] = []
}

enum LearnTalks {
    static var folder: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("learn", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }

    static func load(_ id: UUID) -> LearnTalk? {
        (try? Data(contentsOf: url(id))).flatMap { try? JSONDecoder().decode(LearnTalk.self, from: $0) }
    }
    /// newest first
    static func all() -> [LearnTalk] {
        let fs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return fs.compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(LearnTalk.self, from: $0) } }
            .sorted { $0.last > $1.last }
    }
    static func save(_ t: LearnTalk) {
        if let d = try? JSONEncoder().encode(t) { try? d.write(to: url(t.id), options: .atomic) }
    }
    static func delete(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }
}

/// the saved conversations, under the topics
struct LearnTalkList: View {
    @ObservedObject var lm: LearnModel
    let open: (LearnTalk) -> Void
    @State private var all = false
    @State private var confirm: LearnTalk?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("之前嘅對話")).font(.headline).padding(.top, 8)
            if lm.saved.isEmpty {
                Text(L("未有。每次對話都會自動儲存，之後可以喺呢度返入去繼續。")).font(.footnote).foregroundStyle(Theme.muted)
            }
            ForEach(all ? lm.saved : Array(lm.saved.prefix(5))) { t in
                HStack(spacing: 8) {
                    Button { open(t) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.topic).font(.body.weight(.semibold)).lineLimit(1)
                            Text(L("\(Self.when(t.last)) · \(LearnLevel(rawValue: t.level)?.name ?? t.level) · \(t.turns.count) 句")).font(.caption).foregroundStyle(Theme.muted)
                            if let l = t.turns.last { Text(l.ja).font(.footnote).foregroundStyle(Theme.muted).lineLimit(1) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                        // beside the conversation (iPad): which one is open
                        .overlay { if lm.talk?.id == t.id { RoundedRectangle(cornerRadius: 12).stroke(Theme.accent(.jp), lineWidth: 2) } }
                        .foregroundStyle(.white)
                    }
                    .accessibilityElement(children: .combine)
                    Button { confirm = t } label: {
                        Image(systemName: "trash").frame(width: 42, height: 42)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(Theme.muted)
                    }
                    .accessibilityLabel(L("刪除"))
                }
            }
            if !all, lm.saved.count > 5 {
                CourseChip(t: L("顯示全部 \(lm.saved.count) 段"), icon: "chevron.down") { all = true }
            }
        }
        .alert(L("刪除「\(confirm?.topic ?? "")」？"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(L("刪除"), role: .destructive) { if let t = confirm { lm.delete(t.id) }; confirm = nil }
            Button(L("取消"), role: .cancel) { confirm = nil }
        } message: { Text(L("刪咗攞唔返。")) }
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: Me.lang == .en ? "en_US" : "zh_Hant_HK")
        f.dateFormat = Calendar.current.isDateInToday(d) ? L("'今日' HH:mm") : L("M月d日 HH:mm")
        return f.string(from: d)
    }
}
