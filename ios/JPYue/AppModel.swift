import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var history: [Msg] = []
    @Published var active: Side?
    @Published var live: [Side: String] = [:]
    @Published var status: [Side: String] = [:]
    @Published var note = ""
    @Published var convos: [Convo] = []
    @Published var currentSummary = ""
    /// the other person (top half) is typing: show their half upright
    @Published var topTyping = false
    /// I am typing in my half (iPad on its side: the keyboard leaves no room for both halves)
    @Published var bottomTyping = false
    /// bumped when both halves should show the newest line: app opened or back from background, back on the 翻譯 page
    @Published var jumpToEnd = 0
    private var translating = false
    private var silenceTask: Task<Void, Never>?
    private var askedPermission = false
    let speech = SpeechInput()
    let speaker = Speaker()
    private let d = UserDefaults.standard

    init() {
        // build 17: translation thinks harder by default
        if !d.bool(forKey: "effortHigh17") {
            if d.string(forKey: K.effort) != "low" { d.set("high", forKey: K.effort) }
            d.set(true, forKey: "effortHigh17")
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["SEED30"] == "1" { Self.seedBuild30() }
        #endif
        Store.migrate()
        Me.migrate()
        history = Store.loadCurrent()
        convos = Store.loadConvos()
    }

    #if DEBUG
    /// test only: put back data the way build 30 kept it (UserDefaults), with recordings, to test the move to files
    static func seedBuild30() {
        let d = UserDefaults.standard
        try? FileManager.default.removeItem(at: Store.dir)
        d.removeObject(forKey: "store31")
        func msg(_ i: Int, _ at: Date, jp: Bool) -> Msg {
            var m = Msg(from: jp ? .jp : .hk, src: jp ? "テスト\(i)番目の車検証です" : "測試第\(i)句")
            m.lang = jp ? .ja : .yue; m.to = jp ? .yue : .ja
            m.out = jp ? "測試第\(i)句（譯）" : "テスト\(i)（訳）"
            m.at = at; m.done = true
            m.audio = "seed-\(i).m4a"
            FileManager.default.createFile(atPath: Clips.url(m.audio!).path, contents: Data("x".utf8))
            return m
        }
        let start = Date().addingTimeInterval(-2 * 3600)
        let cur = (0..<65).map { msg($0, start.addingTimeInterval(Double($0) * 20), jp: $0 % 2 == 0) }
        d.set(try! JSONEncoder().encode(cur), forKey: K.log)
        let cs = (0..<3).map { k -> Convo in
            let day = Date().addingTimeInterval(-Double(k + 1) * 86400)
            let ms = (0..<5).map { msg(100 + k * 10 + $0, day.addingTimeInterval(Double($0) * 60), jp: $0 % 2 == 0) }
            return Convo(date: day, topic: "car", msgs: ms)
        }
        d.set(try! JSONEncoder().encode(cs), forKey: K.convos)
    }
    #endif

    /// every line of the conversation on screen, no limit (build 31)
    func save() { Store.saveCurrent(history) }

    /// a new line after a long quiet spell starts a new conversation, so each meeting is its own entry in 對話記錄
    static let splitAfter: TimeInterval = 30 * 60
    func splitIfStale() {
        let last = history.filter { $0.done && !$0.failed }.compactMap(\.at).max()
        if let last, Date().timeIntervalSince(last) > Self.splitAfter { clear() }
    }

    func statusText(_ s: Side) -> String { status[s] ?? s.idle }

    // MARK: mic

    func tapMic(_ side: Side) {
        if active == side { finish(side); return }
        if let a = active { cancel(a, quiet: true) }
        Task { await start(side) }
    }

    /// the recording of the line being said now
    private var clip: String?

    private func start(_ side: Side) async {
        if !askedPermission {
            if let err = await SpeechInput.askPermission() { note = err; return }
            askedPermission = true
        }
        speaker.stop()
        active = side
        live[side] = ""
        status[side] = side.prep
        note = ""
        clip = d.flag(K.record, true) ? UUID().uuidString + ".m4a" : nil
        do {
            try speech.start(locale: side.locale, recordTo: clip.map(Clips.url), onText: { [weak self] t in
                guard let self, self.active == side else { return }
                self.live[side] = t
                self.status[side] = side.listen
                self.armSilence(side)
            }, onEnd: { [weak self] err in
                guard let self, self.active == side else { return }
                // the recognizer stopped by itself (about a minute, or an error): use what we have
                if let err { self.note = L("語音識別：\(err)") }
                self.finish(side)
            })
            status[side] = side.listen
        } catch {
            active = nil
            status[side] = nil
            note = L("開唔到咪：\(error.localizedDescription)")
        }
    }

    private func armSilence(_ side: Side) {
        silenceTask?.cancel()
        let secs = d.num(K.silence, 3)
        guard secs > 0 else { return }
        silenceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finish(side)
        }
    }

    func finish(_ side: Side) {
        guard active == side else { return }
        silenceTask?.cancel()
        let text = speech.stop()
        active = nil
        live[side] = ""
        status[side] = nil
        let c = clip
        clip = nil
        if text.isEmpty { Clips.delete(c) } else { translate(side, text, clip: c) }
    }

    /// stop the mic and any voice (before subtitle mode takes the mic)
    func stopMic() {
        if let a = active { cancel(a, quiet: true) }
        speaker.stop()
    }

    func cancel(_ side: Side, quiet: Bool = false) {
        guard active == side else { return }
        silenceTask?.cancel()
        speech.stop()
        Clips.delete(clip)
        clip = nil
        active = nil
        live[side] = ""
        status[side] = nil
        if !quiet { note = side.lang.t("キャンセルしました", "已取消，冇翻譯", "Cancelled") }
    }

    // MARK: translate

    func translate(_ side: Side, _ raw: String, clip: String? = nil) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { Clips.delete(clip); return }
        guard !translating else { note = L("翻譯緊，等一陣"); Clips.delete(clip); return }
        splitIfStale()
        var m = Msg(from: side, src: text)
        m.lang = side.lang
        m.to = side.other.lang
        m.audio = clip
        history.append(m)
        run(history.count - 1)
    }

    /// translate (again) the message at index i
    private func run(_ i: Int) {
        translating = true
        let m = history[i]
        let side = m.from
        status[side] = side.busy
        let prompt = Claude.buildPrompt(src: m.srcLang, dst: m.outLang, text: m.src, history: Array(history[..<i]))
        let id = m.id
        Task {
            do {
                let raw = try await Claude.stream(prompt, model: d.str(K.model, "claude-opus-5-5"), effort: d.str(K.effort, "high")) { t in
                    self.update(id) { $0.out = Claude.splitGuess(t).out }
                }
                let g = Claude.splitGuess(raw)
                translating = false
                status[side] = nil
                if g.out.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<skip>") {
                    // only a backchannel like はい: nothing to translate or read out, keep listening
                    update(id) { $0.out = ""; $0.guess = ""; $0.done = true; $0.skipped = true }
                    save()
                    return
                }
                let out = m.outLang.chinese ? Strs.script(g.out) : g.out
                update(id) { $0.out = out; $0.guess = g.guess; $0.done = true }
                save()
                if d.flag(K.speak, true) { speaker.speak(out, side: side.other, lang: m.outLang, toOther: true) }
                enrich(id)
            } catch {
                update(id) { $0.out = L("（翻譯失敗：\(error.localizedDescription)）"); $0.done = true; $0.failed = true }
                save()
                translating = false
                status[side] = nil
            }
        }
    }

    private func update(_ id: UUID, _ f: (inout Msg) -> Void) {
        guard let i = history.firstIndex(where: { $0.id == id }) else { return }
        f(&history[i])
    }

    /// fix what was heard, then translate again
    func retranslate(_ id: UUID, src: String) {
        guard !translating, let i = history.firstIndex(where: { $0.id == id }) else { note = L("翻譯緊，等一陣再改"); return }
        let s = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        history[i].src = s; history[i].out = ""; history[i].guess = ""; history[i].yue = ""; history[i].en = ""; history[i].rb = nil
        history[i].done = false; history[i].failed = false
        run(i)
    }

    /// fix the translation itself
    func setOut(_ id: UUID, out: String) {
        update(id) { $0.out = out; $0.yue = ""; $0.en = ""; $0.guess = ""; $0.rb = nil }
        save()
        enrich(id)
    }

    /// kana readings for any Japanese (shown over kanji to the non-Japanese side), and for what I said in Cantonese,
    /// a back-translation into Cantonese (and English) so I can check it
    private func enrich(_ id: UUID) {
        guard d.flag(K.extras, true), let m = history.first(where: { $0.id == id }) else { return }
        let ja = m.jaText ?? ""
        let wantRb = !ja.isEmpty && ja.range(of: "\\p{Han}", options: .regularExpression) != nil
        // what I said (in my language) and its Japanese: a back-translation into my language, and English for
        // Cantonese and Mandarin speakers (an English speaker's back-translation already is English)
        let wantBack = m.srcLang != .ja && !m.out.isEmpty
        let wantEn = wantBack && m.srcLang.chinese
        guard wantRb || wantBack else { return }
        var parts: [String] = []
        var keys: [String] = []
        var prompt = ""
        if wantRb {
            prompt += "Japanese text A:\n\(ja)\n\n"
            parts.append("\"ruby\": text A copied exactly, character for character, except that " + Furigana.inlineRule)
            keys.append("\"ruby\": \"...\"")
        }
        if wantBack {
            prompt += "\(m.outLang.english) text B:\n\(m.out)\n\n"
            parts.append("\"yue\": translate text B back into \(m.srcLang.writing), faithfully and literally enough that the speaker can check whether it says what was meant, including its politeness level.")
            keys.append("\"yue\": \"...\"")
            if wantEn {
                parts.append("\"en\": the same check of text B in English.")
                keys.append("\"en\": \"...\"")
            }
        }
        prompt += "Tasks:\n" + parts.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        prompt += "\nReply with only a JSON object: {" + keys.joined(separator: ", ") + "}"
        let out = m.out
        Task {
            var j: [String: Any] = [:]
            if let raw = try? await Claude.stream(prompt, model: "claude-haiku-5-5", onText: { _ in }),
               let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let o = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any] { j = o }
            update(id) { m in
                guard m.out == out else { return }
                if wantBack { m.yue = Strs.script((j["yue"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) }
                if wantEn { m.en = (j["en"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            if wantRb {
                // readings the AI wrote into its copy, placed on the real text; kanji it missed go back to it once
                let first = Furigana.parse(j["ruby"] as? String ?? "").pairs
                let rb = await Furigana.complete([(ja, first)])[0]
                // set even when empty: then the device's dictionary fills what is left
                update(id) { m in if m.out == out { m.rb = rb } }
            }
            save()
        }
    }

    /// keep the conversation in the history list, then start a new one
    func clear() {
        // every finished line, also ones that failed to translate or were only はい: nothing is dropped
        let msgs = history.filter { $0.done }
        if !msgs.isEmpty {
            let c = Convo(date: msgs.first?.at ?? Date(), topic: d.str(K.topic, "general"), msgs: msgs, summary: currentSummary)
            Store.save(c)
            convos.insert(c, at: 0)
        }
        history = []
        currentSummary = ""
        save()
    }

    func deleteConvos(_ ids: Set<UUID>) {
        convos.filter { ids.contains($0.id) }.flatMap { $0.msgs }.forEach { Clips.delete($0.audio) }
        convos.removeAll { ids.contains($0.id) }
        ids.forEach(Store.delete)
    }

    // MARK: summary and sharing

    /// convoID nil = the conversation on screen now
    func summarize(_ convoID: UUID?) async throws {
        let msgs = convoID.flatMap { id in convos.first { $0.id == id }?.msgs } ?? history.filter { $0.done && !$0.failed && $0.skipped != true }
        guard !msgs.isEmpty else { return }
        let lines = msgs.map { $0.srcLang.english + " speaker: " + $0.src + " (translated: " + $0.out + ")" }.joined(separator: "\n")
        let me = Me.lang
        let prompt = """
        Below is a conversation between a Japanese speaker and a \(me.english) speaker, through an interpreter.

        <conversation>
        \(lines)
        </conversation>

        Write a short summary for the \(me.english) speaker, in \(me.writing).
        Use these headings, and leave out any that has nothing:
        \(L("重點："))the main points, as short bullets
        \(L("傾好咗："))anything agreed, with exact prices, quantities, dates, times, names and places
        \(L("跟進："))things someone still has to do
        Reply with the summary only.
        """
        let s = try await Claude.stream(prompt, model: d.str(K.model, "claude-opus-5-5"), effort: "low", onText: { _ in })
        if let id = convoID, let i = convos.firstIndex(where: { $0.id == id }) {
            convos[i].summary = s
            Store.save(convos[i])
        } else {
            currentSummary = s
        }
    }

    func transcript(msgs: [Msg], summary: String, date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = L("yyyy年M月d日 HH:mm")
        let t2 = DateFormatter(); t2.dateFormat = "HH:mm:ss"
        let end = msgs.compactMap(\.at).max() ?? date
        var t = L("翻譯 對話記錄 \(f.string(from: date)) – \(t2.string(from: end))\n")
        if !summary.isEmpty { t += L("\n【摘要】\n\(summary)\n") }
        t += L("\n【對話】\n")
        for m in msgs {
            let at = m.at.map { "[\(t2.string(from: $0))] " } ?? ""
            t += at + m.srcLang.short + "：" + m.src + (m.audio != nil ? L("　（錄音：\(m.audio!)）") : "") + "\n　→ " + m.out + "\n"
        }
        return t
    }
}
