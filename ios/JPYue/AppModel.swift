import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var history: [Msg] = []
    @Published var active: Side?
    @Published var live: [Side: String] = [:]
    @Published var status: [Side: String] = [:]
    @Published var note = ""
    private var translating = false
    private var silenceTask: Task<Void, Never>?
    private var askedPermission = false
    let speech = SpeechInput()
    let speaker = Speaker()
    private let d = UserDefaults.standard

    init() {
        if let data = d.data(forKey: K.log), let h = try? JSONDecoder().decode([Msg].self, from: data) { history = h }
    }

    func save() {
        if let data = try? JSONEncoder().encode(Array(history.suffix(60))) { d.set(data, forKey: K.log) }
    }

    func statusText(_ s: Side) -> String { status[s] ?? s.idle }

    // MARK: mic

    func tapMic(_ side: Side) {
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

    func finish(_ side: Side) {
        guard active == side else { return }
        silenceTask?.cancel()
        let text = speech.stop()
        active = nil
        live[side] = ""
        status[side] = nil
        if !text.isEmpty { translate(side, text) }
    }

    func cancel(_ side: Side, quiet: Bool = false) {
        guard active == side else { return }
        silenceTask?.cancel()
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
                update(id) { $0.out = g.out; $0.guess = g.guess; $0.done = true }
                save()
                if d.flag(K.speak, true) { speaker.speak(g.out, side: side.other) }
                enrich(id)
            } catch {
                update(id) { $0.out = "（翻譯失敗：\(error.localizedDescription)）"; $0.done = true; $0.failed = true }
            }
            translating = false
            status[side] = nil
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

    func clear() { history = []; save() }
}
