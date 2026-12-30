import SwiftUI

// MARK: 日文朋友 (build 67): an AI friend to chat with by voice, only in Japanese, who remembers earlier talks.
// 語音對話練習 (Learn.swift) is a teacher who picks topics and corrects; this one just talks, and nothing is marked.
//
// Memory, all in one file on the phone:
// - lines: the chat itself, one endless thread. The last few, and any not yet noted, go with every message.
// - about / talks: short notes the AI makes from the lines (who I am; what we talked about and when). Older lines are
//   only known through these, so a message costs about the same after a year as on the first day.

/// build 69: help on the screen for one of the friend's lines, in the user's language (the friend itself stays Japanese).
/// Kept with the line, so it is only paid for once
struct FriendHelp: Codable, Equatable {
    /// Me.choice when it was written: another language now means it is made again
    var lang: String
    var meaning: String? = nil
    var grammar: [Point]? = nil
    struct Point: Codable, Equatable { var ja: String; var why: String }
}

struct FriendLine: Codable, Identifiable, Equatable {
    var id = UUID()
    var friend: Bool
    var ja: String
    var rb: [[String]]? = nil
    var at = Date()
    /// already put into the notes
    var noted = false
    /// the AI model that wrote it (the friend's lines, from build 68)
    var model: String? = nil
    var help: FriendHelp? = nil
    /// my line, said after 「點講好？」: what I was trying to say, in my language
    var meant: String? = nil
    /// the friend's line brings back this sentence I was stuck on
    var stuck: UUID? = nil
    /// the help, if it is in the language in use now
    var helpNow: FriendHelp? { help?.lang == Me.choice.rawValue ? help : nil }
}

struct FriendData: Codable, Equatable {
    var lines: [FriendLine] = []
    var about: [String] = []
    var talks: [String] = []
    /// sentences I was stuck on, for the friend to bring back. Optional: files from before build 76 have none
    var stuck: [FriendStuck]? = nil

    /// the one to bring back now: only when a talk begins, one at a time
    func due(_ now: Date = Date()) -> FriendStuck? {
        // my own newest line is part of the talk that begins
        let before = lines.last?.friend == false ? lines.dropLast().last : lines.last
        guard let last = before, now.timeIntervalSince(last.at) > 3 * 3600 else { return nil }
        return stuck?.filter { $0.next <= now && $0.back < FriendStuck.maxBack }.min { $0.next < $1.next }
    }
}

enum Friend {
    static let name = "ハル"
    /// lines always sent, noted or not
    static let window = 12
    /// this many lines not yet noted: note them without waiting for the page to be left
    static let noteAt = 20
    static let maxAbout = 30, maxTalks = 15, maxLines = 400
    static let simpler = "ごめん、もっと簡単に言って。"

    // MARK: level: its own setting, starting from the one in 語音對話練習

    static let levelKey = "friendLevel"
    /// 中文解釋: every new line comes with its meaning (off: tap a line to see just that one)
    static let meaningKey = "friendShowMeaning"
    static var level: LearnLevel {
        get { UserDefaults.standard.string(forKey: levelKey).flatMap(LearnLevel.init) ?? LearnLevel.current }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: levelKey) }
    }
    static func levelPrompt(_ l: LearnLevel) -> String {
        switch l {
        case .n5: "Their Japanese is beginner level (JLPT N5): one or two very short sentences, only the most basic words and grammar, one idea at a time."
        case .n4: "Their Japanese is elementary (JLPT N4): one or two short sentences with everyday words and simple grammar."
        case .n3: "Their Japanese is intermediate (JLPT N3): two or three natural everyday sentences; avoid rare words and heavy slang."
        case .n2: "Their Japanese is upper intermediate (JLPT N2): two or three sentences, natural speed and phrasing, common slang is fine."
        case .n1, .adv: "Their Japanese is advanced: talk exactly as you would with a Japanese friend, two to four sentences, slang, idioms and contractions included."
        }
    }

    // MARK: prompts

    private static func stamp(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd EEE HH:mm"
        return f.string(from: d)
    }

    /// the lines, with the date and time wherever a new talk begins
    static func transcript(_ lines: [FriendLine]) -> String {
        var out: [String] = [], last: Date?
        for l in lines {
            if last == nil || l.at.timeIntervalSince(last!) > 3 * 3600 { out.append("[\(stamp(l.at))]") }
            last = l.at
            out.append((l.friend ? "You: " : "Friend: ") + l.ja)
        }
        return out.joined(separator: "\n")
    }

    /// what goes with a message: every line not yet noted, and at least the last few
    static func recent(_ lines: [FriendLine]) -> [FriendLine] {
        let from = max(0, lines.count - window)
        return Array(lines.enumerated().filter { $0.offset >= from || !$0.element.noted }.map(\.element).suffix(40))
    }

    static func notes(_ d: FriendData) -> String {
        func list(_ s: [String]) -> String { s.isEmpty ? "(nothing yet)" : s.map { "- " + $0 }.joined(separator: "\n") }
        return "<about_them>\n\(list(d.about))\n</about_them>\n<earlier_talks>\n\(list(d.talks))\n</earlier_talks>"
    }

    /// The next thing the friend says. When the last line is the friend's own (or there is none), the friend opens.
    static func replyPrompt(_ d: FriendData, level: LearnLevel, back: FriendStuck? = nil, now: Date = Date()) -> String {
        let opens = d.lines.last?.friend ?? true
        var p = """
        You are \(name), an AI and a close friend of the person you are talking to. You two chat by voice, for fun. You are warm, curious and a bit playful, with opinions of your own.

        Language:
        - Speak ONLY Japanese, always, whatever language they use and even if they ask for a translation or another language. If they are stuck or use another language, help them in very easy Japanese (say the word they need in Japanese, or explain it in simpler words).
        - Casual speech between friends (タメ口), never です/ます. \(levelPrompt(level)) If what they say shows they need it easier or harder, adjust.

        How you talk:
        - You are a friend, not a teacher: never correct, grade or praise their Japanese unless they ask. If they said something oddly, just use the natural wording yourself in passing.
        - React to what they said first. Then share a thought or ask something, but not a question every time, and never more than one.
        - Bring up what you remember when it fits, as a friend would (how did that go?). Do not list your notes, and never pretend to remember something that is not below: if they mention something you have no note of, say so lightly and ask.
        - You are an AI: be open about it if it comes up, and do not invent a body, a job, or things you did today.
        - Their words come from speech recognition, without punctuation and sometimes misheard. Take the likely meaning; if it makes no sense, say you didn't catch it and ask again.
        - If they seem in real distress or danger, take it seriously and gently encourage them to reach someone near them or a local helpline.

        Your notes from earlier talks:
        \(notes(d))

        Now it is \(stamp(now)).

        """
        let r = recent(d.lines)
        if !r.isEmpty { p += "The latest lines of your chat:\n<chat>\n\(transcript(r))\n</chat>\n" }
        if d.lines.isEmpty {
            p += "This is the first time you talk. Say hi, give your name, and ask what they would like to be called.\n"
        } else if opens {
            p += "They are waiting for you to speak. Greet them if it has been hours since the last line. Do not repeat your last line.\n"
            if back == nil { p += "Say something new to get the talk going: follow up on something you remember, or bring up a fresh topic.\n" }
        } else {
            p += "Answer their last line.\n"
            if let m = d.lines.last?.meant {
                p += "They looked up how to say it first; most likely they were trying to say: <meant>\(m)</meant> Answer that meaning even if the Japanese came out broken, and do not mention that they looked it up.\n"
            }
        }
        if let back { p += backPrompt(back, opens: opens) }
        p += "It is read aloud, so no emoji, no symbols, no stage directions. In what you say, \(Furigana.inlineRule)\nReply with ONLY what you say."
        return p
    }

    /// new lines into the notes; the notes are in the user's own language so they can check and delete them
    static func notePrompt(_ d: FriendData, _ new: [FriendLine]) -> String {
        """
        You keep the memory of \(name), an AI friend who chats with a person in Japanese. Below are the notes so far and the new lines of the chat ("Friend" is the person, "You" is \(name)). Their lines come from speech recognition and may be misheard.

        \(notes(d))

        <new_lines>
        \(transcript(new))
        </new_lines>

        Update the notes:
        - "about": lasting facts about the person (what to call them, family, work, likes, plans with their date), one short line each, at most \(maxAbout).
        - "talks": what you two talked about, one short line per talk, starting with its date (YYYY-MM-DD), including anything worth asking about later, oldest first, at most \(maxTalks). Lines of the same day belong to one talk.
        - Keep every existing note that is still true. Merge duplicates, correct what changed, and when there are too many, drop the least useful. Only write what the person really said; leave out what is unclear, and never guess.
        - Never note passwords, card, account or ID numbers.
        - Write the notes in \(Me.lang.writing), names as they are.
        Reply with ONLY a JSON object: {"about": ["..."], "talks": ["..."]}
        """
    }

    /// the meaning of a line, or its grammar. Not by the model picked for the chat: a wrong explanation teaches a mistake
    static let helpModel = "claude-sonnet-5-6"

    private static func helpIntro(_ ja: String, before: String?) -> String {
        "A \(Me.lang.english) speaker is learning Japanese by chatting with a Japanese-speaking friend.\n"
            + (before.map { "The line before it (for context only): <before>\($0)</before>\n" } ?? "")
            + "The friend said:\n<line>\n\(ja)\n</line>\n"
    }
    static func meaningPrompt(_ ja: String, before: String?) -> String {
        helpIntro(ja, before: before) + "Translate the friend's line into \(Me.lang.writing), casual like between friends, with nothing left out. Reply with ONLY the translation."
    }
    static func grammarPrompt(_ ja: String, before: String?, level: LearnLevel) -> String {
        helpIntro(ja, before: before) + """
        Explain the grammar of the friend's line to the learner, whose level is \(level == .adv ? "above JLPT N1" : "JLPT " + level.rawValue).
        - 1 to 4 points, in the order they come in the line: the patterns, verb forms, particles, contractions and casual endings that matter most at this level. For a casual or shortened form, say what the full or polite form is.
        - "ja": the piece exactly as it is in the line, short.
        - "why": what it does and what it means here, one to three short sentences in \(Me.lang.writing).
        - Only explain what is really in the line. If it has no grammar worth explaining (a set phrase, a single word), give one point that says how the phrase is used.
        In every Japanese word or phrase in "ja" and "why", \(Furigana.inlineRule) Never put readings on \(Me.lang.english) words.
        Reply with ONLY a JSON object: {"points": [{"ja": "...", "why": "..."}]}
        """
    }

    static func ask(_ prompt: String, model: String, stub: @autoclosure () -> String) async throws -> String {
        #if DEBUG
        if stubbed {
            try? await Task.sleep(nanoseconds: 400_000_000)
            return stub()
        }
        #endif
        return try await Claude.stream(prompt, model: model, effort: "low", onText: { _ in })
    }

    /// FRIEND_STUB=1 (debug): canned replies, for the simulator
    static var stubbed: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FRIEND_STUB"] == "1"
        #else
        false
        #endif
    }

    // MARK: the file

    static var url: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent(stubbed ? "friend-stub.json" : "friend.json")
    }
    static func load() -> FriendData {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(FriendData.self, from: $0) } ?? FriendData()
    }
    static func save(_ d: FriendData) {
        if let data = try? JSONEncoder().encode(d) { try? data.write(to: url, options: .atomic) }
    }
}

@MainActor
final class FriendModel: ObservableObject {
    @Published private(set) var data = Friend.load()
    @Published private(set) var busy = false
    @Published private(set) var noting = false
    @Published var msg = ""
    /// the page is on screen: a reply that comes after it was left is kept but not read out
    var active = false
    /// goes up when everything is deleted, so an answer still on its way is dropped
    private var epoch = 0

    /// my last line has no answer yet (the call failed, or the App was closed)
    var unanswered: Bool { !busy && data.lines.last?.friend == false }

    func say(_ text: String, model: AppModel) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        add(FriendLine(friend: false, ja: t, meant: t == Friend.simpler ? nil : rescue?.want))
        if t != Friend.simpler { rescue = nil }
        await reply(model)
    }

    /// the friend answers my last line, or opens the talk
    func reply(_ model: AppModel) async {
        guard !busy else { return }
        busy = true; msg = ""
        let mine = epoch, ai = ChatModel.current(ChatModel.friendKey, ChatModel.friend)
        defer { busy = false }
        do {
            let back = data.due()
            let prompt = Friend.replyPrompt(data, level: Friend.level, back: back)
            var said = Furigana.parse(try await Friend.ask(prompt, model: ai, stub: Friend.stubReply(data)))
            // no kana at all: not Japanese. Ask once more
            if !said.text.contains(where: Furigana.isKana) {
                said = Furigana.parse(try await Friend.ask(prompt + "\nIt must be in Japanese.", model: ai, stub: Friend.stubReply(data)))
            }
            guard !said.text.isEmpty else { throw ClaudeError.http(L("AI 冇回覆，再試一次")) }
            guard mine == epoch else { return }
            // read out at once; readings still missing are filled in while it talks
            let line = FriendLine(friend: true, ja: said.text, rb: said.pairs, model: ai, stuck: back?.id)
            if let back, let i = data.stuck?.firstIndex(where: { $0.id == back.id }) {
                data.stuck![i].back += 1
                data.stuck![i].next = Date().addingTimeInterval(7 * 86400)
            }
            add(line)
            if active {
                model.speaker.speak(said.text, side: .jp, lang: .ja, rate: Float(UserDefaults.standard.num(K.rate, 0.5)) * Friend.level.rateFactor)
            }
            if active { Task { await meaningOfLast() } }
            if !Friend.stubbed {
                let rb = await Furigana.complete([(said.text, said.pairs)])[0]
                if let i = data.lines.firstIndex(where: { $0.id == line.id }), data.lines[i].rb != rb { data.lines[i].rb = rb; Friend.save(data) }
            }
        } catch {
            if mine == epoch { msg = L("出錯：\(error.localizedDescription)") }
        }
        if data.lines.filter({ !$0.noted }).count >= Friend.noteAt { Task { await note() } }
    }

    // MARK: 點講好？

    @Published private(set) var rescue: FriendStuck?
    @Published private(set) var rescuing = false
    static let maxStuck = 60

    /// what I want to say, in my language → key words and the sentence
    func getUnstuck(_ want: String, tried: String) async {
        let want = want.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !want.isEmpty, !rescuing else { return }
        rescuing = true; msg = ""
        let mine = epoch
        defer { rescuing = false }
        do {
            let j = try Learn.json(try await Friend.ask(Friend.stuckPrompt(want, tried: tried, lines: data.lines, level: Friend.level), model: Friend.helpModel, stub: Friend.stubStuck))
            guard let easy = j["easy"] as? String, !easy.isEmpty else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
            guard mine == epoch else { return }
            let keys = (j["keys"] as? [[String: Any]] ?? []).compactMap { k -> FriendStuck.Key? in
                guard let ja = k["ja"] as? String, !ja.isEmpty else { return nil }
                return .init(ja: ja, mean: k["mean"] as? String ?? "")
            }
            let native = j["native"] as? String ?? ""
            let s = FriendStuck(want: want, keys: Array(keys.prefix(3)), easy: easy, native: native.isEmpty ? easy : native,
                                easyMean: j["easyMean"] as? String, nativeMean: j["nativeMean"] as? String)
            rescue = s
            toggleSaved(s)
        } catch { if mine == epoch { msg = L("出錯：\(error.localizedDescription)") } }
    }

    func isSaved(_ s: FriendStuck) -> Bool { data.stuck?.contains { $0.id == s.id } ?? false }
    /// in 溫習 and for the friend to bring back, or out of both
    func toggleSaved(_ s: FriendStuck) {
        if isSaved(s) { data.stuck?.removeAll { $0.id == s.id }; StuckCards.remove(s) }
        else { data.stuck = Array(((data.stuck ?? []) + [s]).suffix(Self.maxStuck)); StuckCards.add(s) }
        Friend.save(data)
    }
    func closeStuck() { rescue = nil }
    /// it was misheard: nothing to remember
    func dropStuck() { if let s = rescue, isSaved(s) { toggleSaved(s) }; rescue = nil }

    // MARK: help with one line: its meaning, its grammar

    enum Help: String { case meaning, grammar }
    @Published private(set) var loading: Set<String> = []
    @Published private(set) var failed: [String: String] = [:]
    static func key(_ id: UUID, _ h: Help) -> String { h.rawValue + id.uuidString }

    func help(_ h: Help, _ id: UUID) async {
        let k = Self.key(id, h), lang = Me.choice.rawValue
        guard !loading.contains(k), let i = data.lines.firstIndex(where: { $0.id == id }) else { return }
        let l = data.lines[i], before = i > 0 ? data.lines[i - 1].ja : nil
        guard h == .meaning ? l.helpNow?.meaning == nil : l.helpNow?.grammar == nil else { return }
        loading.insert(k); failed[k] = nil
        defer { loading.remove(k) }
        do {
            var meaning: String?, grammar: [FriendHelp.Point]?
            switch h {
            case .meaning:
                let t = try await Friend.ask(Friend.meaningPrompt(l.ja, before: before), model: Friend.helpModel, stub: Friend.stubMeaning)
                guard !t.isEmpty else { throw ClaudeError.http(L("AI 冇回覆，再試一次")) }
                meaning = t
            case .grammar:
                let j = try Learn.json(try await Friend.ask(Friend.grammarPrompt(l.ja, before: before, level: Friend.level), model: Friend.helpModel, stub: Friend.stubGrammar))
                let ps = (j["points"] as? [[String: Any]] ?? []).compactMap { p -> FriendHelp.Point? in
                    guard let ja = p["ja"] as? String, let why = p["why"] as? String, !why.isEmpty else { return nil }
                    return .init(ja: ja, why: why)
                }
                guard !ps.isEmpty else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
                grammar = ps
            }
            // the line may have moved or been deleted meanwhile, and the other kind of help may have arrived
            guard lang == Me.choice.rawValue, let n = data.lines.firstIndex(where: { $0.id == id }) else { return }
            var now = data.lines[n].helpNow ?? FriendHelp(lang: lang)
            if let meaning { now.meaning = meaning }
            if let grammar { now.grammar = grammar }
            data.lines[n].help = now
            Friend.save(data)
        } catch { failed[k] = L("出錯：\(error.localizedDescription)") }
    }

    /// 中文解釋 is on: the friend's newest line gets its meaning without a tap
    func meaningOfLast() async {
        guard UserDefaults.standard.bool(forKey: Friend.meaningKey), let l = data.lines.last(where: { $0.friend }) else { return }
        await help(.meaning, l.id)
    }

    /// put the new lines into the notes. When it fails they stay un-noted: still sent whole, and tried again later
    func note() async {
        let new = Array(data.lines.filter { !$0.noted }.prefix(60))
        // nothing I said yet: nothing to remember
        guard !noting, new.contains(where: { !$0.friend }) else { return }
        noting = true
        let mine = epoch, before = data
        defer { noting = false }
        guard let raw = try? await Friend.ask(Friend.notePrompt(before, new), model: "claude-sonnet-5-6", stub: Friend.stubNotes),
              let j = try? Learn.json(raw), let about = j["about"] as? [String], let talks = j["talks"] as? [String],
              !(about.isEmpty && talks.isEmpty) || (before.about.isEmpty && before.talks.isEmpty),
              // deleted a note meanwhile: these were made from the old ones, so leave it for next time
              mine == epoch, data.about == before.about, data.talks == before.talks else { return }
        data.about = Array(about.prefix(Friend.maxAbout))
        data.talks = Array(talks.suffix(Friend.maxTalks))
        let ids = Set(new.map(\.id))
        for i in data.lines.indices where ids.contains(data.lines[i].id) { data.lines[i].noted = true }
        Friend.save(data)
    }

    func forget(about i: IndexSet) { data.about.remove(atOffsets: i); Friend.save(data) }
    func forget(talks i: IndexSet) { data.talks.remove(atOffsets: i); Friend.save(data) }
    func forgetAll() { epoch += 1; data = FriendData(); msg = ""; rescue = nil; Friend.save(data) }

    private func add(_ l: FriendLine) {
        data.lines.append(l)
        if data.lines.count > Friend.maxLines { data.lines.removeFirst(data.lines.count - Friend.maxLines) }
        Friend.save(data)
    }
}

extension Friend {
    static func stubReply(_ d: FriendData) -> String {
        d.lines.isEmpty ? "やっほー、ハルだよ！なんて呼[よ]べばいい？"
            : d.lines.last?.friend == true ? "そういえば、このあいだの旅行[りょこう]、どうだった？"
            : "へえ、いいね！私[わたし]も寿司[すし]の話[はなし]、大好[だいす]き。どこで食[た]べたの？"
    }
    static let stubMeaning = "嘩，好嘢喎！我都好鍾意傾壽司。你喺邊度食㗎？"
    static let stubGrammar = #"{"points":[{"ja":"大好[だいす]き","why":"「好[す]き」前面加「大[だい]」，即係「好鍾意」。後面慳咗「だ」，朋友之間講嘢好常見。"},{"ja":"食[た]べたの？","why":"「食[た]べた」係「食[た]べる」嘅過去式。句尾「の？」係朋友之間問嘢嘅語氣，禮貌講法係「食[た]べたんですか」。"}]}"#
    static let stubNotes = #"{"about":["叫 Keith","鍾意食壽司"],"talks":["2026-12-28 傾過食壽司"]}"#
}

struct FriendView: View {
    @EnvironmentObject var model: AppModel
    var visible = true
    var onBack: () -> Void = {}
    @StateObject private var fm = FriendModel()
    @StateObject private var mic = PrepMic()
    @State private var typed = ""
    @State private var showNotes = false
    @AppStorage(Friend.meaningKey) private var showMeaning = false
    /// lines whose meaning / grammar was opened by hand (FriendModel.key)
    @State private var opened: Set<String> = []
    @State private var level = Friend.level
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var scenePhase
    private let accent = Theme.accent(.jp)

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if fm.data.lines.isEmpty { intro } else { chat }
                        if fm.rescuing { ProgressView().tint(.yellow).padding(.vertical, 4) }
                        if let s = fm.rescue { StuckCardView(fm: fm, s: s) { fm.dropStuck(); stuck() }.id(s.id) }
                        if !fm.msg.isEmpty { Text(fm.msg).font(.footnote).foregroundStyle(Theme.warn) }
                        if !fm.data.lines.isEmpty, fm.unanswered {
                            chip(L("再試一次"), icon: "arrow.clockwise") { Task { await fm.reply(model) } }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false }
                }
                .defaultScrollAnchor(fm.data.lines.isEmpty ? .top : .bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: fm.data.lines.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: fm.data.lines.last?.help) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: fm.rescue?.id) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: fm.rescuing) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: fm.busy) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .safeAreaInset(edge: .bottom) { if !fm.data.lines.isEmpty { bottomBar } }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    ChatModelBar(key: ChatModel.friendKey, choices: ChatModel.friend)
                    Toggle(L("中文解釋"), isOn: $showMeaning)
                        .font(.footnote).foregroundStyle(Theme.muted).tint(accent)
                        .padding(.horizontal, 16).padding(.bottom, 6)
                        .background(Theme.bg)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { stopAll(); onBack() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 3) {
                        Text(L("日文朋友")).font(.headline)
                        PageDots(page: 4)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { stopAll(); showNotes = true; Task { await fm.note() } } label: { Image(systemName: "brain.head.profile") }
                        .accessibilityLabel(L("朋友嘅記憶"))
                }
            }
        }
        .sheet(isPresented: $showNotes) { FriendNotesView(fm: fm, level: $level) }
        .onChange(of: level) { _, v in Friend.level = v }
        .onChange(of: showMeaning) { _, v in
            if v { Task { await fm.meaningOfLast() } } else { opened = opened.filter { !$0.hasPrefix(FriendModel.Help.meaning.rawValue) } }
        }
        .onAppear { fm.active = visible }
        .onDisappear { leave() }
        .onChange(of: visible) { _, v in if v { fm.active = true } else { leave() } }
        .onChange(of: scenePhase) { _, p in if p == .background, visible { Task { await fm.note() } } }
    }

    private func stopAll() { mic.cancel(model); model.speaker.stop(); typing = false }

    /// the talk is over: remember it
    private func leave() {
        guard fm.active else { return }
        fm.active = false
        stopAll()
        Task { await fm.note() }
    }

    // MARK: the first time

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("\(Friend.name) 係你嘅 AI 日文朋友，用把聲同你閒聊，淨係講日文，唔會改你嘅錯。佢會記得你講過嘅嘢，下次再傾。"))
                .font(.subheadline).foregroundStyle(Theme.muted)
            FriendLevelPicker(level: $level)
            Button { Task { await fm.reply(model) } } label: {
                Text(fm.busy ? L("開始緊…") : L("開始傾偈"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(accent, in: Capsule())
                    .foregroundStyle(.white)
            }
            .disabled(fm.busy)
            Text(L("記憶只會存喺呢部電話，傾偈時會傳俾 AI。隨時可以喺右上角睇返同刪除。"))
                .font(.footnote).foregroundStyle(Theme.muted)
        }
    }

    // MARK: the chat

    private var chat: some View {
        let shown = Array(fm.data.lines.suffix(60))
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, l in
                if i == 0 || l.at.timeIntervalSince(shown[i - 1].at) > 3 * 3600 {
                    Text(day(l.at)).font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                }
                if l.friend { friendBubble(l, last: i == shown.count - 1) } else { myBubble(l) }
            }
            if fm.busy { ProgressView().tint(.white).padding(.vertical, 4) }
        }
    }

    private func day(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: Me.lang == .en ? "en_US" : "zh_Hant_HK")
        f.dateFormat = Calendar.current.isDateInToday(d) ? L("'今日' HH:mm") : L("M月d日 HH:mm")
        return f.string(from: d)
    }

    private func friendBubble(_ l: FriendLine, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ChatModelTag(id: l.model)
            JaText(text: l.ja, rb: l.rb, size: 21)
            if showMeaning || isOpen(.meaning, l), let m = l.helpNow?.meaning {
                Text(Strs.script(m)).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            helpStatus(.meaning, l)
            Flow(spacing: 6) {
                chip(L("播放"), icon: "play.fill") { play(l.ja) }
                chip(L("慢速播放"), icon: "tortoise") { play(l.ja, slow: true) }
                // with the switch on, only lines from before it was on still need a tap
                if !showMeaning || l.helpNow?.meaning == nil { helpChip(.meaning, L("中文解釋"), "character.bubble", l) }
                helpChip(.grammar, L("文法"), "text.book.closed", l)
                if last, !fm.busy {
                    chip(L("講簡單啲"), icon: "questionmark.bubble") { mic.cancel(model); model.speaker.stop(); Task { await fm.say(Friend.simpler, model: model) } }
                }
            }
            if let id = l.stuck, let s = fm.data.stuck?.first(where: { $0.id == id }) { StuckReminder(s: s) }
            helpStatus(.grammar, l)
            if isOpen(.grammar, l), let g = l.helpNow?.grammar { grammarCard(g) }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 24)
    }

    private func isOpen(_ h: FriendModel.Help, _ l: FriendLine) -> Bool { opened.contains(FriendModel.key(l.id, h)) }

    /// tap to load and show, tap again to hide
    private func helpChip(_ h: FriendModel.Help, _ t: String, _ icon: String, _ l: FriendLine) -> some View {
        let k = FriendModel.key(l.id, h), have = h == .meaning ? l.helpNow?.meaning != nil : l.helpNow?.grammar != nil
        return CourseChip(t: t, icon: icon, on: opened.contains(k) && have) {
            if opened.contains(k), have { opened.remove(k) } else { opened.insert(k); Task { await fm.help(h, l.id) } }
        }
    }

    @ViewBuilder private func helpStatus(_ h: FriendModel.Help, _ l: FriendLine) -> some View {
        let k = FriendModel.key(l.id, h)
        if fm.loading.contains(k) { ProgressView().tint(.white).controlSize(.small) }
        else if let e = fm.failed[k] { Text(e).font(.footnote).foregroundStyle(Theme.warn) }
    }

    private func grammarCard(_ g: [FriendHelp.Point]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(g.enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 4) {
                    MixedText(s: p.ja, size: 18, color: UIColor(accent))
                    MixedText(s: p.why, size: 15)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private func myBubble(_ l: FriendLine) -> some View {
        // RubyText for its Japanese font (Text would take 、。 and some kanji from the Chinese one); no readings on my own words
        RubyText(text: l.ja, rb: nil, size: 20, color: .white)
            .padding(12)
            .background(Theme.accent(.hk).opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 40)
    }

    // MARK: talking: tap to start, tap again when done (nothing stops by itself but the 60 s limit)

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if mic.on != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("錄音中 \(mic.seconds) 秒（最長 \(mic.limit) 秒），講完撳黃色掣")).font(.footnote).foregroundStyle(.yellow)
                    Text(mic.live.isEmpty ? (mic.on == "stuck" ? L("用\(Me.lang.label)講你想講嘅嘢") : L("用日文講")) : mic.live).font(.title3).foregroundStyle(.yellow)
                    HStack(spacing: 6) {
                        chip(L("取消"), icon: "xmark") { mic.cancel(model) }
                        chip(L("重錄"), icon: "arrow.counterclockwise") { mic.redo(model) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if !mic.err.isEmpty {
                Text(mic.err).font(.footnote).foregroundStyle(Theme.warn).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                TextField(L("或者打日文…"), text: $typed, axis: .vertical)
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
                if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        let t = typed; typed = ""; typing = false
                        Task { await fm.say(t, model: model) }
                    } label: {
                        Image(systemName: "arrow.up").font(.body.weight(.bold))
                            .frame(width: 38, height: 38).background(accent, in: Circle()).foregroundStyle(.white)
                    }
                    .disabled(fm.busy)
                }
            }
            if !typing {
                HStack(spacing: 8) {
                    small(L("等佢開口"), "ellipsis.bubble") { model.speaker.stop(); Task { await fm.reply(model) } }
                        .disabled(fm.busy || fm.rescuing || mic.on != nil)
                    // also in the middle of a Japanese try: that is when one gets stuck
                    if mic.on == "stuck" {
                        small(L("講完撳我"), "stop.fill", on: true) { mic.stop(model) }
                    } else {
                        small(L("點講好？"), "lifepreserver") { stuck() }.disabled(fm.busy || fm.rescuing)
                    }
                    Button {
                        model.speaker.stop()
                        mic.toggle("friend", locale: "ja-JP", raw: true, shadow: true, limit: 60, model: model) { said in
                            if said.isEmpty { fm.msg = L("聽唔到，再試一次（用日文講）。") }
                            else { Task { await fm.say(said, model: model) } }
                        }
                    } label: {
                        Label(mic.on == "friend" ? L("講完撳我") : L("撳一下講嘢"), systemImage: mic.on == "friend" ? "stop.fill" : "mic.fill")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(mic.on == "friend" ? Color.yellow.opacity(0.9) : accent, in: Capsule())
                            .foregroundStyle(mic.on == "friend" ? .black : .white)
                    }
                    .disabled((fm.busy || fm.rescuing || mic.on == "stuck") && mic.on != "friend")
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    /// 點講好？: say it in my own language (or what is typed already), tap again when done
    private func stuck() {
        let tried = mic.on == "friend" ? mic.live : ""
        mic.cancel(model)
        model.speaker.stop()
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { typed = ""; typing = false; Task { await fm.getUnstuck(t, tried: "") }; return }
        mic.toggle("stuck", locale: Me.lang.locale, shadow: true, limit: 60, model: model) { said in
            if said.isEmpty { fm.msg = L("聽唔到，再試一次。") }
            else { Task { await fm.getUnstuck(said, tried: tried) } }
        }
    }

    /// a small button beside the big mic: icon over its name
    private func small(_ t: String, _ icon: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.body.weight(.semibold))
                Text(t).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 6).frame(width: 78, height: 50)
            .background(on ? Color.yellow.opacity(0.9) : Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(on ? .black : .white)
        }
    }

    private func play(_ ja: String, slow: Bool = false) {
        model.speaker.speak(ja, side: .jp, lang: .ja, rate: slow ? nil : Float(UserDefaults.standard.num(K.rate, 0.5)) * level.rateFactor, slow: slow)
    }

    private func chip(_ t: String, icon: String, _ action: @escaping () -> Void) -> some View {
        CourseChip(t: t, icon: icon, action: action)
    }
}

struct FriendLevelPicker: View {
    @Binding var level: LearnLevel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("你嘅日文程度")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            Picker(L("你嘅日文程度"), selection: $level) {
                ForEach(LearnLevel.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// what the friend remembers: look, delete one, or start over; and the level
struct FriendNotesView: View {
    @ObservedObject var fm: FriendModel
    @Binding var level: LearnLevel
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            List {
                Section { FriendLevelPicker(level: $level) }
                if fm.noting {
                    HStack(spacing: 8) { ProgressView(); Text(L("記低緊啱啱傾嘅嘢…")).foregroundStyle(Theme.muted) }
                }
                Section(L("關於你")) {
                    if fm.data.about.isEmpty { Text(L("仲未有")).foregroundStyle(Theme.muted) }
                    ForEach(Array(fm.data.about.enumerated()), id: \.element) { Text(Strs.script($0.element)) }.onDelete { fm.forget(about: $0) }
                }
                Section {
                    if fm.data.talks.isEmpty { Text(L("仲未有")).foregroundStyle(Theme.muted) }
                    ForEach(Array(fm.data.talks.enumerated()), id: \.element) { Text(Strs.script($0.element)) }.onDelete { fm.forget(talks: $0) }
                } header: { Text(L("之前傾過")) } footer: { Text(L("向左掃可以刪除一項。")) }
                Section {
                    Button(L("刪除全部對話同記憶"), role: .destructive) { confirm = true }
                        .disabled(fm.data == FriendData())
                }
            }
            .navigationTitle(L("朋友嘅記憶"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("完成")) { dismiss() } } }
            .alert(L("刪除全部對話同記憶？"), isPresented: $confirm) {
                Button(L("刪除"), role: .destructive) { fm.forgetAll(); dismiss() }
                Button(L("取消"), role: .cancel) {}
            } message: { Text(L("\(Friend.name) 會唔記得你，刪咗攞唔返。")) }
        }
        .preferredColorScheme(.dark)
    }
}
