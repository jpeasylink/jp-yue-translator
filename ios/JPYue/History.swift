import SwiftUI


private func topicLabel(_ id: String) -> String {
    let l = Topics.list.first { $0.id == id }?.label ?? ""
    return id == "general" ? L("一般") : l
}

private let timeFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
private var dayFmt: DateFormatter { let f = DateFormatter(); f.dateFormat = L("yyyy年M月d日（EEE）"); f.locale = Locale(identifier: Me.lang == .en ? "en_US" : "zh_Hant_HK"); return f }

/// 今日 / 昨日 / 2026年12月15日（週二）
private func dayLabel(_ d: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(d) { return L("今日") }
    if cal.isDateInYesterday(d) { return L("昨日") }
    return dayFmt.string(from: d)
}

/// "14:05–14:32"
private func span(_ msgs: [Msg], from: Date) -> String {
    let times = msgs.compactMap(\.at)
    let a = times.min() ?? from, b = times.max() ?? from
    return timeFmt.string(from: a) == timeFmt.string(from: b) ? timeFmt.string(from: a) : "\(timeFmt.string(from: a))–\(timeFmt.string(from: b))"
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var confirmDelete: Convo?

    private func matches(_ msgs: [Msg], _ summary: String) -> Bool {
        query.isEmpty || summary.localizedCaseInsensitiveContains(query)
            || msgs.contains { $0.src.localizedCaseInsensitiveContains(query) || $0.out.localizedCaseInsensitiveContains(query)
                || $0.yue.localizedCaseInsensitiveContains(query) || $0.en.localizedCaseInsensitiveContains(query) }
    }

    private var filtered: [Convo] { model.convos.filter { matches($0.msgs, $0.summary) }.sorted { $0.date > $1.date } }

    /// conversations by the day they started, newest day first
    private var days: [(String, [Convo])] {
        var out: [(String, [Convo])] = []
        for c in filtered {
            let k = dayLabel(c.date)
            if let i = out.firstIndex(where: { $0.0 == k }) { out[i].1.append(c) } else { out.append((k, [c])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                let now = model.history.filter { $0.done }
                if !now.isEmpty && matches(now, model.currentSummary) {
                    Section(L("而家呢段（\(dayLabel(now.first?.at ?? Date()))）")) {
                        NavigationLink { ConvoDetail(convoID: nil) } label: {
                            row(date: now.first?.at ?? Date(), topic: UserDefaults.standard.str(K.topic, "general"), msgs: now)
                        }
                    }
                }
                ForEach(days, id: \.0) { day, cs in
                    Section(day) {
                        ForEach(cs) { c in
                            NavigationLink { ConvoDetail(convoID: c.id) } label: { row(date: c.date, topic: c.topic, msgs: c.msgs) }
                                .swipeActions {
                                    Button(L("刪除"), role: .destructive) { confirmDelete = c }
                                }
                        }
                    }
                }
                if model.convos.isEmpty {
                    Section {} footer: {
                        Text(L("每段對話都會連日期、時間同錄音一直存喺部機，唔會自動刪。撳主畫面嘅「新對話」掣，或者停咗 30 分鐘再講嘢，就會開新一段。"))
                    }
                }
            }
            .readable(900)
            .searchable(text: $query, prompt: L("搜尋全部對話（日文／廣東話）"))
            .navigationTitle(L("對話記錄"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
            .alert(L("刪除呢段對話？"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
                Button(L("刪除"), role: .destructive) {
                    if let c = confirmDelete { model.deleteConvos([c.id]) }
                    confirmDelete = nil
                }
                Button(L("取消"), role: .cancel) { confirmDelete = nil }
            } message: {
                if let c = confirmDelete {
                    Text(L("\(dayLabel(c.date)) \(span(c.msgs, from: c.date))，\(c.msgs.count) 句，連錄音一齊刪，刪咗攞唔返。"))
                }
            }
        }
    }

    private func row(date: Date, topic: String, msgs: [Msg]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(span(msgs, from: date)).font(.subheadline.weight(.semibold))
                Spacer()
                Text(L("\(topicLabel(topic)) · \(msgs.count) 句")).font(.caption).foregroundStyle(.secondary)
            }
            Text(msgs.first.map { $0.srcLang == .ja ? $0.out : $0.src } ?? "").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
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
    private var msgs: [Msg] { convo?.msgs ?? model.history.filter { $0.done } }
    private var summary: String { convo?.summary ?? model.currentSummary }
    private var date: Date { convo?.date ?? msgs.first?.at ?? Date() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(L("摘要"), systemImage: "sparkles").font(.headline)
                        Spacer()
                        if busy { ProgressView() }
                        else {
                            Button(summary.isEmpty ? L("用 Claude 寫摘要") : L("重新寫")) { makeSummary() }
                                .font(.subheadline)
                        }
                    }
                    if !summary.isEmpty { Text(summary).font(.body).textSelection(.enabled) }
                    else if !busy { Text(L("撳「用 Claude 寫摘要」，會整理重點、傾好咗嘅價錢同條件、要跟進嘅事。")).font(.footnote).foregroundStyle(.secondary) }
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
                            if let at = m.at { Text(timeFmt.string(from: at)).font(.caption).foregroundStyle(Theme.muted) }
                            if let a = m.audio {
                                Button { model.speaker.playClip(a, side: m.from) } label: {
                                    Label(L("原聲"), systemImage: "waveform").font(.caption)
                                }.buttonStyle(.borderless)
                            }
                        }
                        jaOr(m.src, isJa: m.srcLang == .ja, m, size: 17, white: 1)
                        if !m.out.isEmpty { jaOr(m.out, isJa: m.outLang == .ja, m, size: 15, white: 0.62) }
                    }
                    .textSelection(.enabled)
                }
            }
            .padding()
            .readable()
        }
        .background(Theme.surface)
        .navigationTitle("\(dayLabel(date)) \(span(msgs, from: date))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ShareLink(item: model.transcript(msgs: msgs, summary: summary, date: date)) {
                        Label(L("分享文字（每句有時間）"), systemImage: "doc.text")
                    }
                    ShareLink(items: files()) {
                        Label(L("分享文字＋錄音"), systemImage: "waveform")
                    }
                } label: { Image(systemName: "square.and.arrow.up") }
            }
        }
    }

    /// Japanese with furigana (like on the translator page); other languages as plain text
    @ViewBuilder private func jaOr(_ text: String, isJa: Bool, _ m: Msg, size: CGFloat, white: CGFloat) -> some View {
        if isJa {
            JaText(text: text, rb: m.rb ?? [], size: size, color: UIColor(white: white, alpha: 1))
        } else {
            Text(text).font(.system(size: size)).foregroundStyle(Color(white: white))
        }
    }

    /// the transcript as a .txt file, and every recording of the conversation
    private func files() -> [URL] {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmm"
        let txt = FileManager.default.temporaryDirectory.appendingPathComponent(L("對話_\(f.string(from: date)).txt"))
        try? model.transcript(msgs: msgs, summary: summary, date: date).write(to: txt, atomically: true, encoding: .utf8)
        let clips = msgs.compactMap(\.audio).map(Clips.url).filter { FileManager.default.fileExists(atPath: $0.path) }
        return [txt] + clips
    }

    private func makeSummary() {
        busy = true; error = ""
        Task {
            do { try await model.summarize(convoID) } catch { self.error = L("寫唔到摘要：\(error.localizedDescription)") }
            busy = false
        }
    }
}
