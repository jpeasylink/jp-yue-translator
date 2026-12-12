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
    @Published var handsFree = UserDefaults.standard.flag(K.handsFree, false) {
        didSet {
            d.set(handsFree, forKey: K.handsFree)
            note = handsFree ? "自動對話：撳任何一個咪開始，之後一直聽，自動分日文定廣東話，邊個講都得" : ""
            if !handsFree { idleTask?.cancel(); if autoActive { cancelAuto() } }
        }
    }
    private var idleTask: Task<Void, Never>?
    /// auto language mode: listening to both languages at once
    @Published var autoActive = false
    private var detecting = false
    private var translating = false
    private var silenceTask: Task<Void, Never>?
    private var askedPermission = false
    let speech = SpeechInput()
    let speaker = Speaker()
    private let d = UserDefaults.standard

    init() {
        if let data = d.data(forKey: K.log), let h = try? JSONDecoder().decode([Msg].self, from: data) { history = h }
        if let data = d.data(forKey: K.convos), let c = try? JSONDecoder().decode([Convo].self, from: data) { convos = c }
    }

    func saveConvos() {
        if let data = try? JSONEncoder().encode(Array(convos.prefix(200))) { d.set(data, forKey: K.convos) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(Array(history.suffix(60))) { d.set(data, forKey: K.log) }
    }

    func statusText(_ s: Side) -> String { status[s] ?? s.idle }

    // MARK: mic

    func tapMic(_ side: Side) {
        if handsFree {
            if autoActive { finishAuto() } else if active == nil { if detecting { return }; Task { await startAuto() } }
            return
        }
        if active == side { finish(side); return }
        if let a = active { cancel(a, quiet: true) }
        Task { await start(side) }
    }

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
        do {
            try speech.start(locale: side.locale, onText: { [weak self] t in
                guard let self, self.active == side else { return }
                self.live[side] = t
                self.status[side] = side.listen
                self.idleTask?.cancel()
                self.armSilence(side)
            }, onEnd: { [weak self] err in
                guard let self, self.active == side else { return }
                // the recognizer stopped by itself (about a minute, or an error): use what we have
                if let err { self.note = "語音識別：\(err)" }
                self.finish(side)
            })
            status[side] = side.listen
        } catch {
            active = nil
            status[side] = nil
            note = "開唔到咪：\(error.localizedDescription)"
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

    /// hands-free: after a translation has been read out, listen again (both languages)
    private func autoListen(_ side: Side) {
        guard handsFree, active == nil, !autoActive, !translating, !detecting else { return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard handsFree, active == nil, !autoActive, !translating, !detecting else { return }
            await startAuto()
        }
    }

    // MARK: auto language mode

    private func setAutoStatus(_ jp: String?, _ hk: String?) { status[.jp] = jp; status[.hk] = hk }

    private func startAuto() async {
        if !askedPermission {
            if let err = await SpeechInput.askPermission() { note = err; return }
            askedPermission = true
        }
        speaker.stop()
        autoActive = true
        heard = false
        setAutoStatus("聞いています（自動判別）", "聽緊（自動分語言）")
        do {
            try speech.start(locales: [Side.jp.locale, Side.hk.locale], onText: { [weak self] t in
                guard let self, self.autoActive else { return }
                if t.values.contains(where: { !$0.isEmpty }) { self.heard = true }
                self.idleTask?.cancel()
                self.armAutoSilence()
            }, onEnd: { [weak self] err in
                guard let self, self.autoActive else { return }
                if let err { self.note = "語音識別：\(err)" }
                self.finishAuto()
            })
        } catch {
            autoActive = false
            setAutoStatus(nil, nil)
            note = "開唔到咪：\(error.localizedDescription)"
            return
        }
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard let self, !Task.isCancelled, self.autoActive, !self.heard else { return }
            self.cancelAuto()
            self.note = "冇人講嘢，自動對話暫停咗（撳咪繼續）"
        }
    }
    private var heard = false

    private func armAutoSilence() {
        silenceTask?.cancel()
        let secs = max(d.num(K.silence, 3), 1.5)
        silenceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finishAuto()
        }
    }

    func cancelAuto() {
        guard autoActive else { return }
        silenceTask?.cancel()
        idleTask?.cancel()
        speech.stop()
        autoActive = false
        setAutoStatus(nil, nil)
    }

    func finishAuto() {
        guard autoActive else { return }
        silenceTask?.cancel()
        idleTask?.cancel()
        let t = speech.stopAll()
        autoActive = false
        let ja = t[Side.jp.locale] ?? "", yue = t[Side.hk.locale] ?? ""
        guard !(ja.isEmpty && yue.isEmpty) else { setAutoStatus(nil, nil); autoListen(.jp); return }
        // only one recognizer heard anything: that is the language
        if yue.isEmpty { setAutoStatus(nil, nil); translate(.jp, ja); return }
        if ja.isEmpty { setAutoStatus(nil, nil); translate(.hk, yue); return }
        detecting = true
        setAutoStatus("判別中…", "分緊係咩語言…")
        Task {
            let prompt = Claude.detectPrompt(ja: ja, yue: yue, history: history)
            let r = (try? await Claude.stream(prompt, model: "claude-haiku-5-5", onText: { _ in })) ?? ""
            detecting = false
            setAutoStatus(nil, nil)
            let w = r.uppercased()
            if w.contains("NONE") { autoListen(.jp); return }
            if w.contains("YUE") { translate(.hk, yue) }
            else if w.contains("JA") { translate(.jp, ja) }
            else {
                // could not ask Claude: Japanese text with kana is most likely Japanese
                let kana = ja.unicodeScalars.filter { (0x3040...0x30FF).contains($0.value) }.count
                translate(kana * 3 >= ja.count ? .jp : .hk, kana * 3 >= ja.count ? ja : yue)
            }
        }
    }

    func finish(_ side: Side) {
        guard active == side else { return }
        silenceTask?.cancel()
        idleTask?.cancel()
        let text = speech.stop()
        active = nil
        live[side] = ""
        status[side] = nil
        if !text.isEmpty { translate(side, text) }
    }

    func cancel(_ side: Side, quiet: Bool = false) {
        guard active == side else { return }
        silenceTask?.cancel()
        idleTask?.cancel()
        speech.stop()
        active = nil
        live[side] = ""
        status[side] = nil
        if !quiet { note = side == .jp ? "キャンセルしました" : "已取消，冇翻譯" }
    }

    // MARK: translate

    func translate(_ side: Side, _ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !translating else { note = "翻譯緊，等一陣"; return }
        history.append(Msg(from: side, src: text))
        run(history.count - 1)
    }

    /// translate (again) the message at index i
    private func run(_ i: Int) {
        translating = true
        let m = history[i]
        let side = m.from
        status[side] = side.busy
        let prompt = Claude.buildPrompt(from: side, text: m.src, history: Array(history[..<i]))
        let id = m.id
        Task {
            do {
                let raw = try await Claude.stream(prompt, model: d.str(K.model, "claude-opus-5-5"), effort: d.str(K.effort, "medium")) { t in
                    self.update(id) { $0.out = Claude.splitGuess(t).out }
                }
                let g = Claude.splitGuess(raw)
                translating = false
                status[side] = nil
                let next = side.other
                if g.out.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<skip>") {
                    // only a backchannel like はい: nothing to translate or read out, keep listening
                    update(id) { $0.out = ""; $0.guess = ""; $0.done = true; $0.skipped = true }
                    save()
                    autoListen(next)
                    return
                }
                update(id) { $0.out = g.out; $0.guess = g.guess; $0.done = true }
                save()
                if d.flag(K.speak, true) {
                    speaker.speak(g.out, side: side.other) { [weak self] in self?.autoListen(next) }
                } else {
                    autoListen(next)
                }
                enrich(id)
            } catch {
                update(id) { $0.out = "（翻譯失敗：\(error.localizedDescription)）"; $0.done = true; $0.failed = true }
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
        guard !translating, let i = history.firstIndex(where: { $0.id == id }) else { note = "翻譯緊，等一陣再改"; return }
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

    /// kana readings for the Japanese (shown over kanji on the Cantonese side), and for what I said in Cantonese,
    /// a back-translation of the Japanese into Cantonese and English so I can check it
    private func enrich(_ id: UUID) {
        guard d.flag(K.extras, true), let m = history.first(where: { $0.id == id }) else { return }
        let ja = m.from == .hk ? m.out : m.src
        let wantBack = m.from == .hk
        guard !ja.isEmpty, ja.range(of: "\\p{Han}", options: .regularExpression) != nil || wantBack else { return }
        var prompt = """
        Japanese text:
        \(ja)

        Tasks:
        1. "readings": list every word in the text that contains kanji, in the order they appear, as [word exactly as written in the text, reading in hiragana]. Include okurigana in the word if it is attached, e.g. [["東京","とうきょう"],["行きます","いきます"]].
        """
        if wantBack {
            prompt += """

            2. "yue": translate the Japanese text back into Hong Kong Cantonese (Traditional Chinese, colloquial), faithfully and literally enough that a Cantonese speaker can check whether the Japanese says what was meant, including its politeness level.
            3. "en": the same check in English.
            """
        }
        prompt += "\nReply with only a JSON object: {\"readings\": [...]" + (wantBack ? ", \"yue\": \"...\", \"en\": \"...\"" : "") + "}"
        Task {
            guard let raw = try? await Claude.stream(prompt, model: "claude-haiku-5-5", onText: { _ in }),
                  let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
                  let j = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any] else { return }
            update(id) { m in
                guard (m.from == .hk ? m.out : m.src) == ja else { return }
                if let r = j["readings"] as? [[String]] { m.rb = r }
                if wantBack {
                    m.yue = (j["yue"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    m.en = (j["en"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            save()
        }
    }

    /// keep the conversation in the history list, then start a new one
    func clear() {
        let msgs = history.filter { $0.done && !$0.failed && $0.skipped != true }
        if !msgs.isEmpty {
            convos.insert(Convo(date: msgs.first?.at ?? Date(), topic: d.str(K.topic, "general"), msgs: msgs, summary: currentSummary), at: 0)
            saveConvos()
        }
        history = []
        currentSummary = ""
        save()
    }

    func deleteConvos(_ ids: Set<UUID>) {
        convos.removeAll { ids.contains($0.id) }
        saveConvos()
    }

    // MARK: summary and sharing

    /// convoID nil = the conversation on screen now
    func summarize(_ convoID: UUID?) async throws {
        let msgs = convoID.flatMap { id in convos.first { $0.id == id }?.msgs } ?? history.filter { $0.done && !$0.failed && $0.skipped != true }
        guard !msgs.isEmpty else { return }
        let lines = msgs.map { ($0.from == .jp ? "日本人" : "香港人") + "：" + $0.src + "（譯：" + $0.out + "）" }.joined(separator: "\n")
        let prompt = """
        Below is a conversation between a Japanese speaker and a Hong Kong Cantonese speaker, through an interpreter.

        <conversation>
        \(lines)
        </conversation>

        Write a short summary for the Cantonese speaker, in colloquial Hong Kong Cantonese (Traditional Chinese).
        Use these headings, and leave out any that has nothing:
        重點：the main points, as short bullets
        傾好咗：anything agreed, with exact prices, quantities, dates, times, names and places
        跟進：things someone still has to do
        Reply with the summary only.
        """
        let s = try await Claude.stream(prompt, model: d.str(K.model, "claude-opus-5-5"), effort: "low", onText: { _ in })
        if let id = convoID, let i = convos.firstIndex(where: { $0.id == id }) {
            convos[i].summary = s
            saveConvos()
        } else {
            currentSummary = s
        }
    }

    func transcript(msgs: [Msg], summary: String, date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        var t = "日粵翻譯 對話記錄 \(f.string(from: date))\n"
        if !summary.isEmpty { t += "\n【摘要】\n\(summary)\n" }
        t += "\n【對話】\n"
        for m in msgs {
            t += (m.from == .jp ? "日：" : "粵：") + m.src + "\n　→ " + m.out + "\n"
        }
        return t
    }
}
