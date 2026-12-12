import SwiftUI

private let dateFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "M月d日 HH:mm"; return f }()

private func topicLabel(_ id: String) -> String {
    let l = Topics.list.first { $0.id == id }?.label ?? ""
    return id == "general" ? "一般" : l
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private func matches(_ msgs: [Msg], _ summary: String) -> Bool {
        query.isEmpty || summary.localizedCaseInsensitiveContains(query)
            || msgs.contains { $0.src.localizedCaseInsensitiveContains(query) || $0.out.localizedCaseInsensitiveContains(query) }
    }

    private var filtered: [Convo] { model.convos.filter { matches($0.msgs, $0.summary) } }

    var body: some View {
        NavigationStack {
            List {
                let now = model.history.filter { $0.done && !$0.failed && $0.skipped != true }
                if !now.isEmpty && matches(now, model.currentSummary) {
                    Section("而家呢段") {
                        NavigationLink { ConvoDetail(convoID: nil) } label: {
                            row(date: now.first?.at ?? Date(), topic: UserDefaults.standard.str(K.topic, "general"), msgs: now)
                        }
                    }
                }
                Section {
                    ForEach(filtered) { c in
                        NavigationLink { ConvoDetail(convoID: c.id) } label: { row(date: c.date, topic: c.topic, msgs: c.msgs) }
                    }
                    .onDelete { idx in model.deleteConvos(Set(idx.map { filtered[$0].id })) }
                } header: {
                    Text("之前嘅對話")
                } footer: {
                    if model.convos.isEmpty { Text("撳主畫面嘅「新對話」掣，而家呢段就會儲存喺度。") }
                }
            }
            .searchable(text: $query, prompt: "搜尋對話內容")
            .navigationTitle("對話記錄")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func row(date: Date, topic: String, msgs: [Msg]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(dateFmt.string(from: date)).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(topicLabel(topic)) · \(msgs.count) 句").font(.caption).foregroundStyle(.secondary)
            }
            Text(msgs.first.map { $0.srcLang == .yue ? $0.src : ($0.outLang == .yue ? $0.out : $0.src) } ?? "").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct ConvoDetail: View {
    /// nil = the conversation on screen now
    let convoID: UUID?
    @EnvironmentObject var model: AppModel
    @State private var busy = false
    @State private var error = ""

    private var convo: Convo? { convoID.flatMap { id in model.convos.first { $0.id == id } } }
    private var msgs: [Msg] { convo?.msgs ?? model.history.filter { $0.done && !$0.failed && $0.skipped != true } }
    private var summary: String { convo?.summary ?? model.currentSummary }
    private var date: Date { convo?.date ?? msgs.first?.at ?? Date() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("摘要", systemImage: "sparkles").font(.headline)
                        Spacer()
                        if busy { ProgressView() }
                        else {
                            Button(summary.isEmpty ? "用 Claude 寫摘要" : "重新寫") { makeSummary() }
                                .font(.subheadline)
                        }
                    }
                    if !summary.isEmpty { Text(summary).font(.body).textSelection(.enabled) }
                    else if !busy { Text("撳「用 Claude 寫摘要」，會整理重點、傾好咗嘅價錢同條件、要跟進嘅事。").font(.footnote).foregroundStyle(.secondary) }
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(Theme.warn) }
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))

                ForEach(msgs) { m in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(m.srcLang.short)
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Theme.accent(m.from).opacity(0.2), in: Capsule())
                                .foregroundStyle(Theme.accent(m.from))
                            if let at = m.at { Text(dateFmt.string(from: at)).font(.caption2).foregroundStyle(Theme.faint) }
                            if let a = m.audio {
                                Button { model.speaker.playClip(a, side: m.from) } label: {
                                    Label("原聲", systemImage: "waveform").font(.caption)
                                }.buttonStyle(.borderless)
                            }
                        }
                        Text(m.src).font(.body)
                        Text(m.out).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    .textSelection(.enabled)
                }
            }
            .padding()
        }
        .background(Theme.surface)
        .navigationTitle(dateFmt.string(from: date))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: model.transcript(msgs: msgs, summary: summary, date: date)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    private func makeSummary() {
        busy = true; error = ""
        Task {
            do { try await model.summarize(convoID) } catch { self.error = "寫唔到摘要：\(error.localizedDescription)" }
            busy = false
        }
    }
}
