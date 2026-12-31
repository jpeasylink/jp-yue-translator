import SwiftUI

// MARK: 學日文 — chat with an AI tutor in Japanese on any topic; what the mic heard is shown as it was,
// and every answer gets a check: what was wrong, the right way to say it (build 29); 程度 picker (build 52)

struct LearnFeedback: Codable, Equatable {
    var ok = false
    /// pieces of what I said that look wrong or misheard
    var wrong: [String] = []
    var fixed = ""
    var fixedRb: [[String]] = []
    var yue = ""
}

struct LearnTurn: Codable, Identifiable, Equatable {
    var id = UUID()
    var tutor: Bool
    var ja: String
    var rb: [[String]]? = nil
    var yue = ""
    var feedback: LearnFeedback? = nil
    /// the AI model that wrote it (tutor lines)
    var model: String? = nil
    /// my answer was typed, not said
    var typed: Bool? = nil
}

// MARK: 程度 (build 52): how hard the tutor talks, N5 to N1 or 進階

enum LearnLevel: String, CaseIterable, Identifiable {
    case n5 = "N5", n4 = "N4", n3 = "N3", n2 = "N2", n1 = "N1", adv = "adv"
    var id: String { rawValue }
    var name: String { self == .adv ? L("進階") : rawValue }
    /// one line under the picker
    var detail: String {
        switch self {
        case .n5: L("入門：好短嘅句、基本生字，講得慢")
        case .n4: L("初級：日常會話，簡單文法，講得慢少少")
        case .n3: L("中級：自然日常會話，正常語速")
        case .n2: L("中高級：較長嘅句、新聞同工作話題")
        case .n1: L("高級：複雜文法、抽象話題，改錯更嚴格")
        case .adv: L("進階：好似日本人咁講，包括敬語同口語")
        }
    }
    /// what the tutor is told
    var prompt: String {
        switch self {
        case .n5: "Level JLPT N5 (beginner). Use only N5 vocabulary and grammar, very short sentences (one short sentence, at most 10 words), polite です/ます form, and a very easy yes/no or one-word question. Be gentle: only point out mistakes that change the meaning; praise effort."
        case .n4: "Level JLPT N4 (elementary). Use N5-N4 vocabulary and grammar (て-form, ～たい, ～たことがある, simple reasons with から), at most two short sentences, polite form, and an easy question. Correct clear grammar mistakes, kindly."
        case .n3: "Level JLPT N3 (intermediate). Use everyday natural Japanese up to N3 (～ようにする, ～そうだ, ～ば, passive), two sentences, polite form with some natural set phrases. Correct grammar, particles and word choice."
        case .n2: "Level JLPT N2 (upper intermediate). Use natural Japanese up to N2, including topics like work, news and opinions, two or three sentences, and ask for reasons or opinions. Correct grammar, particles, word choice and unnatural phrasing."
        case .n1: "Level JLPT N1 (advanced). Use rich natural Japanese up to N1 (formal written expressions, nuanced grammar), two or three sentences, abstract or detailed questions. Be strict: correct every grammar, particle, word-choice and register mistake, and point out what a native speaker would say instead."
        case .adv: "Level beyond N1 (near-native). Talk exactly like a Japanese adult would at natural speed: switch between proper keigo (尊敬語・謙讓語・丁寧語) in business or service situations and natural casual speech (contractions like ちゃう, じゃん, ってか, っす) with friends, as the topic fits. Use idioms and natural fillers. Be strict: correct grammar, register (keigo level), naturalness and nuance, and suggest how a native speaker would phrase it."
        }
    }
    /// read a little slower for beginners
    var rateFactor: Float { self == .n5 ? 0.8 : self == .n4 ? 0.9 : 1 }

    static let key = "learnLevel"
    /// the chosen level; until one is chosen, the level of the course lesson being learnt (else N5)
    static var current: LearnLevel {
        get {
            if let s = UserDefaults.standard.string(forKey: key), let l = LearnLevel(rawValue: s) { return l }
            if let p = CourseStore.read("progress.json", CourseProgress.self) {
                // the level of the last lesson opened, else the level the course was started at
                let lv = p.last.map { String($0.prefix(2)) } ?? p.start
                if let l = LearnLevel(rawValue: lv) { return l }
                if Syllabus.isPack(lv) { return .adv }
            }
            return .n5
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

enum Learn {
    static var picks: [String] { [L("自我介紹"), L("喺餐廳叫嘢食"), L("買衫"), L("問路"), L("酒店 check-in"), L("天氣"), L("興趣"), L("工作"), L("日本旅行")] }

    static func history(_ turns: [LearnTurn]) -> String {
        // only the last turns: enough to follow the conversation, fewer tokens
        turns.suffix(10).map { ($0.tutor ? "Tutor: " : "Learner: ") + $0.ja }.joined(separator: "\n")
    }

    static func intro(_ level: LearnLevel) -> String { """
    You are a friendly Japanese conversation partner for a \(Me.lang.english) speaker who is learning Japanese.
    \(level.prompt)
    Always end your turn with a question so the conversation keeps going. Stay on the topic.
    All "yue" fields are for the learner and must be in \(Me.lang.writing).
    """ }

    static func startPrompt(topic: String, level: LearnLevel) -> String {
        intro(level) + """

        Topic (given in \(Me.lang.english)): \(topic)
        Start the conversation.
        In the "ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object: {"reply": {"ja": "...", "yue": "\(Me.lang.english) meaning"}}
        """
    }

    static func answerPrompt(topic: String, turns: [LearnTurn], said: String, typed: Bool, level: LearnLevel) -> String {
        let source = typed
            ? "The learner typed this answer."
            : "The learner said this answer aloud; it is EXACTLY what speech recognition heard (no punctuation). Words that look odd, wrong or out of place were most likely mispronounced, so treat them as pronunciation mistakes."
        return intro(level) + """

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

    static func hintPrompt(topic: String, turns: [LearnTurn], level: LearnLevel) -> String {
        intro(level) + """

        Topic (given in \(Me.lang.english)): \(topic)
        The conversation so far:
        <conversation>
        \(history(turns))
        </conversation>
        Suggest 3 different natural replies the learner could say next, from simple to a bit more detailed, all within the level above.
        In every "ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object: {"hints": [{"ja": "...", "yue": "\(Me.lang.english) meaning"}]}
        """
    }

    /// its own setting, not 「翻譯模型」 (build 68)
    static var model: String { ChatModel.current(ChatModel.learnKey, ChatModel.learn) }

    static func json(_ raw: String) throws -> [String: Any] {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
              let j = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any]
        else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
        return j
    }

    static func ask(_ prompt: String, model: String = Learn.model, stub: String) async throws -> String {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LEARN_STUB"] == "1" {
            try? await Task.sleep(nanoseconds: 400_000_000)
            return stub
        }
        #endif
        return try await Claude.stream(prompt, model: model, effort: "low", onText: { _ in })
    }

    #if DEBUG
    static var stubStart: String { ProcessInfo.processInfo.environment["LEARN_STUB_START"] ?? #"{"reply":{"ja":"こんにちは！今日[きょう]は何[なに]を食[た]べたいですか？","yue":"你好！今日想食咩？"}}"# }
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
    /// one for the whole app: a conversation is still there after going to 主頁 and back
    static let shared = LearnModel()

    /// the conversation on screen; nil = choosing a topic
    @Published private(set) var talk: LearnTalk?
    @Published private(set) var saved: [LearnTalk] = LearnTalks.all()
    @Published var hints: [PrepLine] = []
    /// the conversation the AI is working on; it may have been left meanwhile
    @Published private(set) var busyIn: UUID?
    @Published var msg = ""
    /// the page is on screen: a reply that comes after it was left is kept but not read out
    var active = false

    var topic: String { talk?.topic ?? "" }
    var turns: [LearnTurn] { talk?.turns ?? [] }
    var level: LearnLevel { talk.flatMap { LearnLevel(rawValue: $0.level) } ?? LearnLevel.current }
    var busy: Bool { busyIn != nil }
    var busyHere: Bool { busyIn != nil && busyIn == talk?.id }
    /// the AI still owes a line (the call failed, or the App was closed)
    var unanswered: Bool { !busy && talk != nil && turns.last?.tutor != true }

    func start(_ t: String, model: AppModel) async {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy else { return }
        guard !t.isEmpty else { msg = L("請先打或者揀個題目。"); return }
        let n = LearnTalk(topic: t, level: LearnLevel.current.rawValue)
        talk = n; hints = []
        await begin(n, model)
    }

    /// the tutor's first line; the conversation is saved once there is one
    private func begin(_ n: LearnTalk, _ model: AppModel) async {
        let ai = Learn.model, level = self.level
        await run(n.id) {
            let j = try Learn.json(try await Learn.ask(Learn.startPrompt(topic: n.topic, level: level), model: ai, stub: Learn.stubStartOrEmpty))
            try await self.addTutor(j["reply"], to: n.id, by: ai, level: level, model: model)
        }
    }

    func answer(_ said: String, typed: Bool, model: AppModel) async {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !busy, let t = talk else { return }
        let mine = LearnTurn(tutor: false, ja: said, typed: typed)
        change(t.id) { $0.turns.append(mine) }
        await check(mine, before: t.turns, in: t.id, model)
    }

    private func check(_ mine: LearnTurn, before: [LearnTurn], in id: UUID, _ model: AppModel) async {
        hints = []
        let ai = Learn.model, level = self.level, topic = self.topic, said = mine.ja
        await run(id) {
            let j = try Learn.json(try await Learn.ask(Learn.answerPrompt(topic: topic, turns: before, said: said, typed: mine.typed ?? false, level: level), model: ai, stub: Learn.stubAnswerOrEmpty))
            if let f = j["feedback"] as? [String: Any] {
                var fb = LearnFeedback()
                fb.ok = f["ok"] as? Bool ?? false
                fb.wrong = (f["wrong"] as? [String] ?? []).filter { !$0.isEmpty && said.contains($0) }
                let p = Furigana.parse(f["fixed"] as? String ?? "")
                fb.fixed = p.text
                fb.fixedRb = await Furigana.complete([(p.text, p.pairs)])[0]
                fb.yue = f["yue"] as? String ?? ""
                self.change(id) { t in if let i = t.turns.firstIndex(where: { $0.id == mine.id }) { t.turns[i].feedback = fb } }
            }
            try await self.addTutor(j["reply"], to: id, by: ai, level: level, model: model)
        }
    }

    /// ask again for the line that never came
    func retry(_ model: AppModel) async {
        guard unanswered, let t = talk else { return }
        if let mine = t.turns.last { await check(mine, before: Array(t.turns.dropLast()), in: t.id, model) } else { await begin(t, model) }
    }

    func hint() async {
        guard !busy, let t = talk, !t.turns.isEmpty else { return }
        let level = self.level
        await run(t.id) {
            let j = try Learn.json(try await Learn.ask(Learn.hintPrompt(topic: t.topic, turns: t.turns, level: level), stub: Learn.stubHintsOrEmpty))
            let ls = (j["hints"] as? [Any] ?? []).compactMap(Learn.line)
            let done = await Furigana.complete(ls.map { ($0.ja, $0.rb) })
            guard self.talk?.id == t.id else { return }
            self.hints = ls.enumerated().map { PrepLine(ja: $0.element.ja, readings: done[$0.offset], yue: $0.element.yue) }
        }
    }

    // MARK: saved conversations

    /// carry on with an earlier one
    func open(_ t: LearnTalk) { talk = LearnTalks.load(t.id) ?? t; hints = []; msg = "" }
    /// back to the topics and the list
    func leave() { talk = nil; hints = []; msg = "" }
    func delete(_ id: UUID) {
        LearnTalks.delete(id)
        saved.removeAll { $0.id == id }
        if talk?.id == id { leave() }
    }

    /// change a conversation, on screen or already left, and save it. A deleted one stays deleted
    private func change(_ id: UUID, _ f: (inout LearnTalk) -> Void) {
        guard var t = talk?.id == id ? talk : LearnTalks.load(id) else { return }
        f(&t)
        t.last = Date()
        if talk?.id == id { talk = t }
        LearnTalks.save(t)
        saved.removeAll { $0.id == id }
        saved.insert(t, at: 0)
    }

    private func addTutor(_ any: Any?, to id: UUID, by ai: String, level: LearnLevel, model: AppModel) async throws {
        guard let l = Learn.line(any) else { throw ClaudeError.http(L("AI 冇回覆，再試一次")) }
        let rb = await Furigana.complete([(l.ja, l.rb)])[0]
        change(id) { $0.turns.append(LearnTurn(tutor: true, ja: l.ja, rb: rb, yue: l.yue, model: ai)) }
        guard active, talk?.id == id else { return }
        model.speaker.speak(l.ja, side: .jp, lang: .ja, rate: Float(UserDefaults.standard.num(K.rate, 0.5)) * level.rateFactor)
    }

    private func run(_ id: UUID, _ f: @escaping () async throws -> Void) async {
        busyIn = id; msg = ""
        defer { busyIn = nil }
        do { try await f() } catch { if talk?.id == id { msg = L("出錯：\(error.localizedDescription)") } }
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
    var onBack: () -> Void = {}
    @ObservedObject private var lm = LearnModel.shared
    @StateObject private var mic = PrepMic()
    @State private var topicText = ""
    @State private var typed = ""
    @State private var practice: [String: ShadowOutcome] = [:]
    @FocusState private var typing: Bool
    /// show the Cantonese meaning of every line (off: tap 睇中文 on a line to see just that one) (build 30)
    @AppStorage("learnShowYue") private var showYue = true
    @State private var revealed: Set<String> = []
    @State private var level = LearnLevel.current
    private let accent = Theme.accent(.jp)
    @Environment(\.pad) private var pad

    var body: some View {
        NavigationStack {
            // build 81: an iPad on its side keeps the saved conversations beside the open one
            HStack(spacing: 0) {
            if pad == .wide {
                ScrollView { LearnTalkList(lm: lm) { stopAll(); lm.open($0) }.padding(16) }.frame(width: 340)
                Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1).ignoresSafeArea(edges: .bottom)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Color.clear.frame(height: 0).id("top")
                        if lm.talk == nil { topicPicker } else { chat }
                        if !lm.msg.isEmpty { Text(lm.msg).font(.footnote).foregroundStyle(Theme.warn) }
                        if lm.unanswered { small(L("再試一次"), icon: "arrow.clockwise") { Task { await lm.retry(model) } } }
                        if lm.talk == nil, pad != .wide { LearnTalkList(lm: lm) { stopAll(); lm.open($0) } }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(16)
                    .readable()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: lm.turns.count) { _, n in if n > 0 { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } }
                // an earlier conversation opens at its end; the topics open at the top
                .onChange(of: lm.talk?.id) { _, id in
                    mic.cancel(model)   // the open one can be deleted from the list beside it
                    DispatchQueue.main.async { proxy.scrollTo(id == nil ? "top" : "end", anchor: id == nil ? .top : .bottom) }
                }
                .onAppear { if lm.talk != nil { DispatchQueue.main.async { proxy.scrollTo("end", anchor: .bottom) } } }
                .onChange(of: lm.hints) { _, _ in
                    // new hints start hidden again (they reuse the keys h0, h1, h2)
                    revealed = revealed.filter { !$0.hasPrefix("h") }
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
                .onChange(of: lm.busyIn) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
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
            }
            .safeAreaInset(edge: .top, spacing: 0) { ChatModelBar(key: ChatModel.learnKey, choices: ChatModel.learn) }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { stopAll(); onBack() } }
                ToolbarItem(placement: .principal) { Text(L("語音對話練習")).font(.headline) }
                ToolbarItem(placement: .topBarTrailing) {
                    // everything is saved already: this only leaves the conversation
                    if !lm.topic.isEmpty { Button(pad == .wide ? L("新對話") : L("其他對話")) { stopAll(); lm.leave() } }
                }
            }
        }
        .onDisappear { lm.active = false; stopAll() }
        .onAppear {
            lm.active = true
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

    private func stopAll() { mic.cancel(model); model.speaker.stop(); typing = false }

    // MARK: choosing a topic

    private var topicPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("揀程度同題目，AI 老師會用嗰個程度嘅日文同你傾偈。你用日文答，我會照錄你講咗乜，再話你知邊度啱、邊度錯。"))
                .font(.subheadline).foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 6) {
                Text(L("程度")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                Picker(L("程度"), selection: $level) {
                    ForEach(LearnLevel.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: level) { _, v in LearnLevel.current = v }
                Text(level.detail).font(.footnote).foregroundStyle(Theme.muted)
            }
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
                    Text(L("開始傾偈"))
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
                    .disabled(lm.busy)
                }
            }
        }
    }

    // MARK: the conversation

    private var chat: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("程度：\(lm.level.name)　題目：\(lm.topic)")).font(.caption).foregroundStyle(Theme.muted)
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
            if lm.busyHere { ProgressView().tint(.white).padding(.vertical, 4) }
            if !lm.hints.isEmpty {
                Text(L("參考答法")).font(.headline).padding(.top, 4)
                ForEach(Array(lm.hints.enumerated()), id: \.offset) { i, h in
                    lineCard(h, key: "h\(i)", practiceIt: true)
                }
            }
        }
    }

    private func tutorBubble(_ t: LearnTurn) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ChatModelTag(id: t.model)
            lineCard(PrepLine(ja: t.ja, readings: t.rb, yue: t.yue), key: t.id.uuidString, practiceIt: false)
        }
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
            Text(f.ok ? L("正確") : L("建議講法")).font(.subheadline.weight(.semibold))
                .foregroundStyle(f.ok ? Color.green : Theme.warn)
            if !f.ok, !f.fixed.isEmpty {
                JaText(text: f.fixed, rb: f.fixedRb, size: 19)
            }
            if !f.yue.isEmpty { Text(Strs.script(f.yue)).font(.subheadline).foregroundStyle(Theme.muted) }
            if !f.ok, !f.fixed.isEmpty {
                Flow(spacing: 6) {
                    small(L("播放"), icon: "play.fill") { model.speaker.speak(f.fixed, side: .jp, lang: .ja) }
                    small(L("慢速播放"), icon: "tortoise") { slow(f.fixed) }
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
            JaText(text: l.ja, rb: l.readings, size: 21)
            if !l.yue.isEmpty {
                if showYue || revealed.contains(key) {
                    Text(Strs.script(l.yue)).font(.subheadline).foregroundStyle(Theme.muted)
                } else {
                    Button { revealed.insert(key) } label: {
                        Label(L("顯示中文"), systemImage: "eye").font(.footnote).foregroundStyle(Theme.muted)
                            .padding(.vertical, 2)
                    }
                }
            }
            Flow(spacing: 6) {
                small(L("播放"), icon: "play.fill") { model.speaker.speak(l.ja, side: .jp, lang: .ja) }
                small(L("慢速播放"), icon: "tortoise") { slow(l.ja) }
                if practiceIt {
                    small(Shadow.button(mic.on == key, again: practice[key] != nil), icon: Shadow.icon(mic.on == key), on: mic.on == key) {
                        practice[key] = nil
                        mic.toggle(key, locale: "ja-JP", raw: true, shadow: true, model: model) { said in
                            practice[key] = ShadowOutcome(text: L("評分中…"))
                            let wav = mic.lastWav
                            Task { practice[key] = await Shadow.assess(said: said, wav: wav, ja: l.ja, readings: l.readings) }
                        }
                    }
                    if mic.on == key {
                        small(L("取消"), icon: "xmark") { mic.cancel(model) }
                        small(L("重錄"), icon: "arrow.counterclockwise") { mic.redo(model) }
                    }
                    small(L("用呢句答")) { Task { await lm.answer(l.ja, typed: true, model: model) } }
                }
            }
            if mic.on == key {
                Text(Shadow.status(mic)).font(.footnote).foregroundStyle(.yellow)
            } else if !mic.err.isEmpty, mic.errTag == key, practice[key] == nil {
                Text(mic.err).font(.footnote).foregroundStyle(Theme.warn)
            } else if let p = practice[key] {
                ShadowResultView(o: p, ja: l.ja, readings: l.readings)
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("錄音中 \(mic.seconds) 秒（最長 \(mic.limit) 秒），講完撳黃色掣")).font(.footnote).foregroundStyle(.yellow)
                    Text(mic.live.isEmpty ? L("用日文講") : mic.live).font(.title3).foregroundStyle(.yellow)
                    // build 62: said it wrong — throw it away (nothing goes to the tutor), or start again
                    HStack(spacing: 6) {
                        small(L("取消"), icon: "xmark") { mic.cancel(model) }
                        small(L("重錄"), icon: "arrow.counterclockwise") { mic.redo(model) }
                    }
                }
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
                        Label(L("提示"), systemImage: "lightbulb").font(.body.weight(.semibold))
                            .padding(.horizontal, 16).frame(height: 50)
                            .background(Theme.card, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .disabled(lm.busy)
                    Button {
                        model.speaker.stop()
                        mic.toggle("answer", locale: "ja-JP", raw: true, shadow: true, limit: 60, model: model) { said in
                            if said.isEmpty { lm.msg = L("聽唔到，再試一次（用日文講）。") }
                            else { Task { await lm.answer(said, typed: false, model: model) } }
                        }
                    } label: {
                        Label(mic.on == "answer" ? L("錄音中・講完撳呢度") : L("用日文答"), systemImage: mic.on == "answer" ? "stop.fill" : "mic.fill")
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
        .readable()
        .background(.bar)
    }

    private func slow(_ ja: String) {
        model.speaker.speak(ja, side: .jp, lang: .ja, slow: true)
    }

    private func small(_ t: String, icon: String? = nil, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        CourseChip(t: t, icon: icon, on: on, action: action)
    }
}
