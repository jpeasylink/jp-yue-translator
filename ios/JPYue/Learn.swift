import SwiftUI

// MARK: 🎌 學日文 — chat with an AI tutor in Japanese on any topic; what the mic heard is shown as it was,
// and every answer gets a check: what was wrong, the right way to say it (build 29)

struct LearnFeedback: Equatable {
    var ok = false
    /// pieces of what I said that look wrong or misheard
    var wrong: [String] = []
    var fixed = ""
    var fixedRb: [[String]] = []
    var yue = ""
}

struct LearnTurn: Identifiable, Equatable {
    let id = UUID()
    var tutor: Bool
    var ja: String
    var rb: [[String]]? = nil
    var yue = ""
    var feedback: LearnFeedback? = nil
}

enum Learn {
    static var picks: [String] { [L("自我介紹"), L("喺餐廳叫嘢食"), L("買衫"), L("問路"), L("酒店 check-in"), L("天氣"), L("興趣"), L("工作"), L("日本旅行")] }

    static func history(_ turns: [LearnTurn]) -> String {
        // only the last turns: enough to follow the conversation, fewer tokens
        turns.suffix(10).map { ($0.tutor ? "Tutor: " : "Learner: ") + $0.ja }.joined(separator: "\n")
    }

    static var intro: String { """
    You are a friendly Japanese conversation partner for a \(Me.lang.english) speaker who is learning Japanese (beginner to intermediate).
    Speak simple, natural spoken Japanese (polite です/ます form), at most two short sentences per turn, and always end with an easy question so the conversation keeps going. Stay on the topic.
    All "yue" fields are for the learner and must be in \(Me.lang.writing).
    """ }

    static func startPrompt(topic: String) -> String {
        intro + """

        Topic (given in \(Me.lang.english)): \(topic)
        Start the conversation.
        In the "ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object: {"reply": {"ja": "...", "yue": "\(Me.lang.english) meaning"}}
        """
    }

    static func answerPrompt(topic: String, turns: [LearnTurn], said: String, typed: Bool) -> String {
        let source = typed
            ? "The learner typed this answer."
            : "The learner said this answer aloud; it is EXACTLY what speech recognition heard (no punctuation). Words that look odd, wrong or out of place were most likely mispronounced, so treat them as pronunciation mistakes."
        return intro + """

        Topic (given in \(Me.lang.english)): \(topic)
        The conversation so far:
        <conversation>
        \(history(turns))
        </conversation>
        \(source)
        <answer>
        \(said)
        </answer>

        1. Check the answer as a reply to your last line. "ok": true only if it is correct, natural Japanese that makes sense here.
           "wrong": the parts of the answer that are wrong, unnatural or look misheard, each copied EXACTLY as it appears in the answer (empty list if none).
           "fixed": the sentence the learner most likely meant, in correct natural Japanese (the same as the answer if it was fine).
           "yue": one or two short sentences in \(Me.lang.english): what was wrong (pronunciation, grammar, word choice) and how to say it, or praise if it was good.
        2. Then continue the conversation with your next line.
        In the "fixed" and "ja" fields, \(Furigana.inlineRule)
        Reply with ONLY a JSON object:
        {"feedback": {"ok": true, "wrong": ["..."], "fixed": "...", "yue": "..."}, "reply": {"ja": "...", "yue": "\(Me.lang.english) meaning"}}
        """
    }

    static func hintPrompt(topic: String, turns: [LearnTurn]) -> String {
        intro + """

        Topic (given in \(Me.lang.english)): \(topic)
        The conversation so far:
        <conversation>
        \(history(turns))
        </conversation>
        Suggest 3 different short, natural replies the learner could say next, from simple to a bit more detailed.
        In every "ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object: {"hints": [{"ja": "...", "yue": "\(Me.lang.english) meaning"}]}
        """
    }

    static func json(_ raw: String) throws -> [String: Any] {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
              let j = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any]
        else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
        return j
    }

    static func ask(_ prompt: String, stub: String) async throws -> String {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LEARN_STUB"] == "1" {
            try? await Task.sleep(nanoseconds: 400_000_000)
            return stub
        }
        #endif
        return try await Claude.stream(prompt, model: UserDefaults.standard.str(K.model, "claude-opus-5-5"), effort: "low", onText: { _ in })
    }

    #if DEBUG
    static let stubStart = #"{"reply":{"ja":"こんにちは！今日[きょう]は何[なに]を食[た]べたいですか？","yue":"你好！今日想食咩？"}}"#
    static let stubAnswer = #"{"feedback":{"ok":false,"wrong":["すし","食べたいでした"],"fixed":"寿司[すし]が食[た]べたいです。","yue":"「すし」後面要加「が」；想食係「食べたいです」，唔係「食べたいでした」。"},"reply":{"ja":"いいですね！どんな寿司[すし]が好[す]きですか？","yue":"好呀！你鍾意邊種壽司？"}}"#
    static let stubHints = #"{"hints":[{"ja":"マグロが好[す]きです。","yue":"我鍾意吞拿魚。"},{"ja":"サーモンが一番[いちばん]好[す]きです。","yue":"我最鍾意三文魚。"},{"ja":"いろいろ食[た]べたいです。","yue":"我乜都想食吓。"}]}"#
    #endif

    /// a Japanese line with readings from the AI's bracketed copy
    static func line(_ any: Any?) -> (ja: String, rb: [[String]], yue: String)? {
        guard let d = any as? [String: Any], let raw = d["ja"] as? String, !raw.isEmpty else { return nil }
        let p = Furigana.parse(raw)
        return (p.text, p.pairs, (d["yue"] as? String) ?? "")
    }
}

@MainActor
final class LearnModel: ObservableObject {
    @Published var topic = ""
    @Published var turns: [LearnTurn] = []
    @Published var hints: [PrepLine] = []
    @Published var busy = false
    @Published var msg = ""

    func start(_ t: String, model: AppModel) async {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { msg = L("請先打或者揀個題目。"); return }
        topic = t; turns = []; hints = []
        await run(model) {
            let j = try Learn.json(try await Learn.ask(Learn.startPrompt(topic: t), stub: Learn.stubStartOrEmpty))
            try await self.addTutor(j["reply"], model: model)
        }
    }

    func answer(_ said: String, typed: Bool, model: AppModel) async {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !busy else { return }
        let before = turns
        turns.append(LearnTurn(tutor: false, ja: said))
        let idx = turns.count - 1
        hints = []
        await run(model) {
            let j = try Learn.json(try await Learn.ask(Learn.answerPrompt(topic: self.topic, turns: before, said: said, typed: typed), stub: Learn.stubAnswerOrEmpty))
            if let f = j["feedback"] as? [String: Any] {
                var fb = LearnFeedback()
                fb.ok = f["ok"] as? Bool ?? false
                fb.wrong = (f["wrong"] as? [String] ?? []).filter { !$0.isEmpty && said.contains($0) }
                let p = Furigana.parse(f["fixed"] as? String ?? "")
                fb.fixed = p.text
                fb.fixedRb = await Furigana.complete([(p.text, p.pairs)])[0]
                fb.yue = f["yue"] as? String ?? ""
                if idx < self.turns.count { self.turns[idx].feedback = fb }
            }
            try await self.addTutor(j["reply"], model: model)
        }
    }

    func hint() async {
        guard !busy, !turns.isEmpty else { return }
        await run(nil) {
            let j = try Learn.json(try await Learn.ask(Learn.hintPrompt(topic: self.topic, turns: self.turns), stub: Learn.stubHintsOrEmpty))
            let ls = (j["hints"] as? [Any] ?? []).compactMap(Learn.line)
            let done = await Furigana.complete(ls.map { ($0.ja, $0.rb) })
            self.hints = ls.enumerated().map { PrepLine(ja: $0.element.ja, readings: done[$0.offset], yue: $0.element.yue) }
        }
    }

    func reset() { topic = ""; turns = []; hints = []; msg = "" }

    private func addTutor(_ any: Any?, model: AppModel) async throws {
        guard let l = Learn.line(any) else { throw ClaudeError.http(L("AI 冇回覆，再試一次")) }
        let rb = await Furigana.complete([(l.ja, l.rb)])[0]
        turns.append(LearnTurn(tutor: true, ja: l.ja, rb: rb, yue: l.yue))
        model.speaker.speak(l.ja, side: .jp, lang: .ja)
    }

    private func run(_ model: AppModel?, _ f: @escaping () async throws -> Void) async {
        busy = true; msg = ""
        defer { busy = false }
        do { try await f() } catch { msg = L("出錯：\(error.localizedDescription)") }
    }
}

extension Learn {
    #if DEBUG
    static var stubStartOrEmpty: String { stubStart }
    static var stubAnswerOrEmpty: String { stubAnswer }
    static var stubHintsOrEmpty: String { stubHints }
    #else
    static let stubStartOrEmpty = "", stubAnswerOrEmpty = "", stubHintsOrEmpty = ""
    #endif
}

struct LearnView: View {
    @EnvironmentObject var model: AppModel
    var visible = true
    var onBack: () -> Void = {}
    var onNext: () -> Void = {}
    @StateObject private var lm = LearnModel()
    @StateObject private var mic = PrepMic()
    @State private var topicText = ""
    @State private var typed = ""
    @State private var practice: [String: String] = [:]
    @FocusState private var typing: Bool
    /// show the Cantonese meaning of every line (off: tap 👁 睇中文 on a line to see just that one) (build 30)
    @AppStorage("learnShowYue") private var showYue = true
    @State private var revealed: Set<String> = []
    private let accent = Theme.accent(.jp)

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if lm.topic.isEmpty { topicPicker } else { chat }
                        if !lm.msg.isEmpty { Text(lm.msg).font(.footnote).foregroundStyle(Theme.warn) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: lm.turns.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: lm.hints) { _, _ in
                    // new hints start hidden again (they reuse the keys h0, h1, h2)
                    revealed = revealed.filter { !$0.hasPrefix("h") }
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: lm.busy) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .safeAreaInset(edge: .bottom) {
                    if !lm.topic.isEmpty { bottomBar } else if typing {
                        // our own 完成 bar above the keyboard (the system one does not show inside the page view)
                        HStack {
                            Spacer()
                            Button(L("完成")) { typing = false }
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 18).frame(height: 36)
                                .background(accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.bar)
                    }
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { stopAll(); onBack() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 3) {
                        Text(L("🎌 學日文")).font(.headline)
                        PageDots(page: 3)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if lm.topic.isEmpty { Button(L("課程 ›")) { stopAll(); onNext() } }
                    else { Button(L("換題目")) { stopAll(); lm.reset() } }
                }
            }
        }
        .onDisappear { stopAll() }
        .onChange(of: visible) { _, v in if !v { stopAll() } }
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.environment["LEARN_STUB"] == "1", lm.topic.isEmpty {
                Task {
                    await lm.start(L("壽司"), model: model)
                    // as if the mic had heard a wrong answer, then ask for hints
                    await lm.answer("すし食べたいでした", typed: false, model: model)
                    await lm.hint()
                }
            }
            #endif
        }
    }

    private func stopAll() { mic.stop(model); model.speaker.stop(); typing = false }

    // MARK: choosing a topic

    private var topicPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("揀個題目，AI 老師會用簡單日文同你傾偈。你用日文答，我會照錄你講咗乜，再話你知邊度啱、邊度錯。"))
                .font(.subheadline).foregroundStyle(Theme.muted)
            TextField(L("想傾咩？例如：壽司、去旅行、我嘅工作"), text: $topicText, axis: .vertical)
                .lineLimit(1...3)
                .focused($typing)
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 8) {
                Button {
                    mic.toggle("topic", locale: Me.lang.locale, model: model) { t in if !t.isEmpty { topicText = t } }
                } label: {
                    Label(mic.on == "topic" ? L("講完撳我") : L("講廣東話"), systemImage: mic.on == "topic" ? "stop.fill" : "mic.fill")
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(mic.on == "topic" ? Color.yellow.opacity(0.85) : Theme.card, in: Capsule())
                        .foregroundStyle(mic.on == "topic" ? .black : .white)
                }
                Button { typing = false; Task { await lm.start(topicText, model: model) } } label: {
                    Text(lm.busy ? L("開始緊…") : L("開始傾偈"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(accent, in: Capsule())
                        .foregroundStyle(.white)
                }
                .disabled(lm.busy)
            }
            if mic.on == "topic", !mic.live.isEmpty { Text(mic.live).font(.subheadline).foregroundStyle(.yellow) }
            Text(L("快啲揀：")).font(.footnote).foregroundStyle(Theme.muted)
            Flow(spacing: 8) {
                ForEach(Learn.picks, id: \.self) { p in
                    Button { topicText = p; Task { await lm.start(p, model: model) } } label: {
                        Text(p).font(.subheadline).padding(.horizontal, 12).frame(height: 36)
                            .background(Theme.card, in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.15)))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    // MARK: the conversation

    private var chat: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("題目：\(lm.topic)")).font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                Toggle(L("顯示中文"), isOn: $showYue)
                    .font(.footnote).foregroundStyle(.white)
                    .fixedSize()
                    .tint(accent)
                    .onChange(of: showYue) { _, _ in revealed = [] }
            }
            ForEach(lm.turns) { t in
                if t.tutor { tutorBubble(t) } else { myBubble(t) }
            }
            if lm.busy { ProgressView().tint(.white).padding(.vertical, 4) }
            if !lm.hints.isEmpty {
                Text(L("💡 你可以咁答")).font(.headline).padding(.top, 4)
                ForEach(Array(lm.hints.enumerated()), id: \.offset) { i, h in
                    lineCard(h, key: "h\(i)", practiceIt: true)
                }
            }
        }
    }

    private func tutorBubble(_ t: LearnTurn) -> some View {
        lineCard(PrepLine(ja: t.ja, readings: t.rb, yue: t.yue), key: t.id.uuidString, practiceIt: false)
    }

    /// what the mic heard, exactly; the wrong parts in red
    private func myBubble(_ t: LearnTurn) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("你講咗（部機聽到）")).font(.caption2).foregroundStyle(.white.opacity(0.7))
                Text(marked(t.ja, t.feedback?.wrong ?? [])).font(.title3)
            }
            .padding(12)
            .background(Theme.accent(.hk).opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
            if let f = t.feedback { feedbackCard(f) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func marked(_ s: String, _ wrong: [String]) -> AttributedString {
        var a = AttributedString(s)
        a.foregroundColor = .white
        for w in wrong {
            var from = a.startIndex
            while let r = a[from...].range(of: w) {
                a[r].foregroundColor = Color(red: 1, green: 0.42, blue: 0.42)
                a[r].underlineStyle = .single
                from = r.upperBound
            }
        }
        return a
    }

    private func feedbackCard(_ f: LearnFeedback) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(f.ok ? L("✅ 啱晒！") : L("✏️ 應該咁講")).font(.subheadline.weight(.semibold))
                .foregroundStyle(f.ok ? Color.green : Theme.warn)
            if !f.ok, !f.fixed.isEmpty {
                RubyText(text: f.fixed, rb: f.fixedRb, size: 19, color: .white)
            }
            if !f.yue.isEmpty { Text(Strs.script(f.yue)).font(.subheadline).foregroundStyle(Theme.muted) }
            if !f.ok, !f.fixed.isEmpty {
                Flow(spacing: 6) {
                    small(L("▶️ 聽")) { model.speaker.speak(f.fixed, side: .jp, lang: .ja) }
                    small(L("🐢 慢讀")) { slow(f.fixed) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(f.ok ? Color.green.opacity(0.5) : Theme.warn.opacity(0.5)))
    }

    private func lineCard(_ l: PrepLine, key: String, practiceIt: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RubyText(text: l.ja, rb: l.readings, size: 21, color: .white)
            if !l.yue.isEmpty {
                if showYue || revealed.contains(key) {
                    Text(Strs.script(l.yue)).font(.subheadline).foregroundStyle(Theme.muted)
                } else {
                    Button { revealed.insert(key) } label: {
                        Text(L("👁 睇中文")).font(.footnote).foregroundStyle(Theme.muted)
                            .padding(.vertical, 2)
                    }
                }
            }
            Flow(spacing: 6) {
                small(L("▶️ 聽")) { model.speaker.speak(l.ja, side: .jp, lang: .ja) }
                small(L("🐢 慢讀")) { slow(l.ja) }
                if practiceIt {
                    small(mic.on == key ? L("■ 講完撳我") : L("🎤 跟住講"), on: mic.on == key) {
                        practice[key] = L("聽緊…（用日文講）")
                        mic.toggle(key, locale: "ja-JP", raw: true, model: model) { said in
                            guard !said.isEmpty else { practice[key] = L("聽唔到，再試一次。"); return }
                            let p = Int((Prep.similarity(said: said, ja: l.ja, readings: l.readings) * 100).rounded())
                            let verdict = p >= 85 ? L("👍 好準！") : p >= 60 ? L("🙂 唔錯，差少少。") : L("💪 未夠準，聽多次再試。")
                            practice[key] = L("\(verdict)（\(p)%）聽到：\(said)")
                        }
                    }
                    small(L("用呢句答")) { Task { await lm.answer(l.ja, typed: true, model: model) } }
                }
            }
            if mic.on == key, !mic.live.isEmpty {
                Text(L("聽到：\(mic.live)")).font(.footnote).foregroundStyle(.yellow)
            } else if let p = practice[key] {
                Text(p).font(.footnote).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: answering

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if mic.on == "answer" {
                Text(mic.live.isEmpty ? L("聽緊…用日文講") : mic.live)
                    .font(.title3).foregroundStyle(.yellow)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                TextField(L("或者打日文答…"), text: $typed, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($typing)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                if typing {
                    Button(L("完成")) { typing = false }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 38)
                        .background(Theme.card, in: Capsule())
                        .foregroundStyle(.white)
                }
                if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button {
                        let t = typed; typed = ""; typing = false
                        Task { await lm.answer(t, typed: true, model: model) }
                    } label: {
                        Image(systemName: "arrow.up").font(.body.weight(.bold))
                            .frame(width: 38, height: 38).background(accent, in: Circle()).foregroundStyle(.white)
                    }
                    .disabled(lm.busy)
                }
            }
            if !lm.topic.isEmpty, !typing {
                HStack(spacing: 8) {
                    Button { Task { await lm.hint() } } label: {
                        Text(L("💡 提示")).font(.body.weight(.semibold))
                            .padding(.horizontal, 16).frame(height: 50)
                            .background(Theme.card, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .disabled(lm.busy)
                    Button {
                        model.speaker.stop()
                        mic.toggle("answer", locale: "ja-JP", raw: true, model: model) { said in
                            if said.isEmpty { lm.msg = L("聽唔到，再試一次（用日文講）。") }
                            else { Task { await lm.answer(said, typed: false, model: model) } }
                        }
                    } label: {
                        Label(mic.on == "answer" ? L("講完撳我") : L("用日文答"), systemImage: mic.on == "answer" ? "stop.fill" : "mic.fill")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(mic.on == "answer" ? Color.yellow.opacity(0.9) : accent, in: Capsule())
                            .foregroundStyle(mic.on == "answer" ? .black : .white)
                    }
                    .disabled(lm.busy && mic.on != "answer")
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private func slow(_ ja: String) {
        model.speaker.speak(ja, side: .jp, lang: .ja, rate: Float(UserDefaults.standard.num(K.rate, 0.5)) * 0.6)
    }

    private func small(_ t: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.footnote).padding(.horizontal, 10).frame(height: 34)
                .background(on ? Color.yellow.opacity(0.85) : Color.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.25)))
                .foregroundStyle(on ? .black : .white)
        }
    }
}
