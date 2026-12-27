import SwiftUI

// MARK: 會話準備 — plan a question in Japanese, the likely answers, and practise saying it (build 21)

struct PrepLine: Codable, Equatable, Hashable {
    var style: String? = nil
    var ja: String = ""
    var readings: [[String]]? = nil
    var yue: String = ""
}

struct PrepReply: Codable, Equatable, Hashable {
    var ja: String = ""
    var readings: [[String]]? = nil
    var yue: String = ""
    var next: PrepLine? = nil
    var line: PrepLine { PrepLine(ja: ja, readings: readings, yue: yue) }
}

struct PrepVocab: Codable, Equatable, Hashable {
    var ja: String = ""
    var reading: String? = nil
    var yue: String = ""
    var line: PrepLine { PrepLine(ja: ja, readings: reading.map { [[ja, $0]] }, yue: yue) }
}

struct PrepData: Codable, Equatable {
    var ask: [PrepLine] = []
    var replies: [PrepReply]? = nil
    var vocab: [PrepVocab]? = nil
}

struct PrepItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var q: String
    var topic: String
    var date = Date()
    var data: PrepData
}

enum Prep {
    static let savedKey = "prepSaved"

    static func load() -> [PrepItem] {
        guard let d = UserDefaults.standard.data(forKey: savedKey) else { return [] }
        return (try? JSONDecoder().decode([PrepItem].self, from: d)) ?? []
    }

    static func store(_ items: [PrepItem]) {
        if let d = try? JSONEncoder().encode(Array(items.prefix(80))) { UserDefaults.standard.set(d, forKey: savedKey) }
    }

    static var topicLabel: String {
        let d = UserDefaults.standard
        let tv = d.str(K.topic, "general")
        if tv == "custom" {
            let c = d.str(K.custom, "").trimmingCharacters(in: .whitespacesAndNewlines)
            return c.isEmpty ? L("一般") : c
        }
        return (Topics.list.first { $0.id == tv }?.label ?? L("一般")).replacingOccurrences(of: L("主題："), with: "")
    }

    static func prompt(_ q: String) -> String {
        let d = UserDefaults.standard
        let tv = d.str(K.topic, "general")
        let custom = d.str(K.custom, "").trimmingCharacters(in: .whitespacesAndNewlines)
        let topic = tv == "custom" ? (custom.isEmpty ? "" : "The conversation is about: \(custom).") : (Topics.text[tv] ?? "")
        let extra = d.str(K.note, "").trimmingCharacters(in: .whitespacesAndNewlines)
        let me = Me.lang.english
        var p = "A \(me) speaker is about to talk to a Japanese person and wants to prepare. Here is what they want to ask or say, in \(me):\n<q>\n\(q)\n</q>\n"
        if !topic.isEmpty { p += "Setting: \(topic)\n" }
        if !extra.isEmpty { p += "Background notes from the user (names, products, terms):\n\(extra)\n" }
        p += """

        Write natural spoken Japanese that a learner can say aloud. All "yue" fields are for the \(me) speaker and must be in \(Me.lang.writing). The "style" values stay exactly 禮貌, 普通 or 最簡單.
        In every "ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object, no other text:
        {
         "ask": [ 2 or 3 ways to ask it, from most polite to simplest: {"style": "禮貌" | "普通" | "最簡單", "ja": "...", "yue": "\(me) meaning"} ],
         "replies": [ 4 to 6 likely answers the Japanese person may give, covering yes / no / it depends / a question back: {"ja": "...", "yue": "\(me) meaning", "next": {"ja": "what the \(me) speaker can say next", "yue": "\(me) meaning"}} ],
         "vocab": [ up to 8 key words: {"ja": "...", "reading": "hiragana", "yue": "\(me) meaning"} ]
        }
        """
        return p
    }

    static func parse(_ raw: String) throws -> PrepData {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
              let data = try? JSONDecoder().decode(PrepData.self, from: Data(raw[a...b].utf8)), !data.ask.isEmpty
        else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
        return data
    }

    /// take the readings out of the bracketed Japanese, then ask the AI once more for any kanji it missed
    static func withReadings(_ data: PrepData) async -> PrepData {
        var d = data
        func split(_ ja: String, _ rb: [[String]]?) -> (String, [[String]]?) {
            guard ja.contains("[") || ja.contains("［") else { return (ja, rb) }
            let p = Furigana.parse(ja)
            return (p.text, p.pairs)
        }
        d.ask = d.ask.map { var l = $0; (l.ja, l.readings) = split(l.ja, l.readings); return l }
        d.replies = d.replies?.map { r in
            var r = r
            (r.ja, r.readings) = split(r.ja, r.readings)
            if var n = r.next { (n.ja, n.readings) = split(n.ja, n.readings); r.next = n }
            return r
        }
        for i in (d.vocab ?? []).indices where d.vocab![i].ja.contains("[") || d.vocab![i].ja.contains("［") {
            let p = Furigana.parse(d.vocab![i].ja)
            d.vocab![i].ja = p.text
            if d.vocab![i].reading == nil, p.pairs.count == 1, p.pairs[0][0] == p.text { d.vocab![i].reading = p.pairs[0][1] }
        }
        // every line, in one list, for one more call
        var items: [(text: String, rb: [[String]])] = d.ask.map { ($0.ja, $0.readings ?? []) }
        for r in d.replies ?? [] {
            items.append((r.ja, r.readings ?? []))
            if let n = r.next { items.append((n.ja, n.readings ?? [])) }
        }
        let done = await Furigana.complete(items)
        var k = 0
        for i in d.ask.indices { d.ask[i].readings = done[k]; k += 1 }
        for i in (d.replies ?? []).indices {
            d.replies![i].readings = done[k]; k += 1
            if d.replies![i].next != nil { d.replies![i].next!.readings = done[k]; k += 1 }
        }
        return d
    }

    // how close what was said is to the target: compare without punctuation, and also against the kana reading
    static func norm(_ s: String) -> [Character] {
        let h = s.precomposedStringWithCompatibilityMapping.applyingTransform(.hiraganaToKatakana, reverse: true) ?? s
        let drop = Set(" 　、。，,.！!？?「」『』（）()・…ー〜~—―－-\n")
        return h.filter { !drop.contains($0) }.map { $0 }
    }

    static func lev(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    static func similarity(said: String, ja: String, readings: [[String]]?) -> Double {
        let s = norm(said)
        guard !s.isEmpty else { return 0 }
        var kana = ja
        for p in readings ?? [] where p.count == 2 && !p[0].isEmpty {
            if let r = kana.range(of: p[0]) { kana.replaceSubrange(r, with: p[1]) }
        }
        return [ja, kana].map { t -> Double in
            let n = norm(t)
            return n.isEmpty ? 0 : 1 - Double(lev(s, n)) / Double(max(s.count, n.count))
        }.max() ?? 0
    }

    #if DEBUG
    /// for testing in the simulator without the API: launch with PREP_STUB=1
    static let stub = """
    {"ask":[{"style":"禮貌","ja":"一昨日[おととい]こちらで車[くるま]を購入[こうにゅう]した者[もの]ですが、注文書[ちゅうもんしょ]をお持[も]ちしました。それと、今日[きょう]は今[いま]乗[の]っている車[くるま]で来[き]ましたので、買取価格[かいとりかかく]がいくらになるか査定[さてい]していただけますでしょうか？","yue":"測試"},{"style":"普通","ja":"一昨日[おととい] 車[くるま]を買[か]った者[もの]です。注文書[ちゅうもんしょ]を持[も]ってきました。あと、乗[の]ってきた車[くるま]の買取価格[かいとりかかく]を見[み]てもらえますか？","yue":"測試"},{"style":"最簡單","ja":"他[ほか]の色ある？","yue":"有冇其他色？"}],
    "replies":[{"ja":"2018年式[にせんじゅうはちねんしき]のN-BOXで、走行距離は5万[まん]キロくらいです。車検証[しゃけんしょう]を見[み]せていただけますか？","yue":"有呀。","next":{"ja":"見せてください。","yue":"俾我睇下。"}},{"ja":"申[もう]し訳[わけ]ございません、在庫切[ざいこぎ]れです。","yue":"唔好意思，冇貨。","next":{"ja":"取[と]り寄[よ]せできますか？","yue":"可唔可以調貨？"}}],
    "vocab":[{"ja":"在庫","reading":"ざいこ","yue":"存貨"}]}
    """

    #endif
}

extension AppModel {
    /// "拎去用": put a prepared line into the conversation as if I had said it, and read the Japanese out
    func usePrepared(_ line: PrepLine) {
        stopMic()
        splitIfStale()
        var m = Msg(from: .hk, src: line.yue.isEmpty ? line.ja : line.yue)
        m.lang = Me.lang
        m.to = .ja
        m.out = line.ja
        m.rb = line.readings
        m.done = true
        history.append(m)
        save()
        speaker.speak(line.ja, side: .jp, lang: .ja)
    }
}

/// one recording with the app's recognizer, for the prep screen; stops by itself after a short pause
@MainActor
final class PrepMic: ObservableObject {
    @Published var on: String?          // which button is recording
    @Published var live = ""
    /// why the mic could not start (no permission, mic busy); cleared on the next try
    @Published var err = ""
    var errTag: String?
    private var pause: Task<Void, Never>?
    private var finish: ((String) -> Void)?
    private var asked = false
    /// build 60: the sound of the last 跟讀 try as WAV (only when an Azure key is set)
    private(set) var lastWav: Data?

    /// shadow: 跟讀練習 (build 51) — listen to the whole sentence: Apple closing its recognition task at a pause no
    /// longer ends it (continuous), and it ends on ~1.3 s of quiet in the mic sound after speech started, at 10 s, or
    /// when 「講完」 is tapped. Before, it ended on the recognizer's first final result or on 1.8 s without new text,
    /// which cut 「それは何ですか」 off after 「それ」.
    /// build 61: in shadow mode (all Japanese spoken for learning) nothing stops by itself any more — beginners pause
    /// mid-sentence. The user taps to start and taps again when done; `limit` seconds is only a safety stop.
    @Published var seconds = 0
    private(set) var limit = 30

    /// build 62: the same recording started again (重錄)
    private var again: (() -> Void)?

    func toggle(_ tag: String, locale: String, raw: Bool = false, shadow: Bool = false, limit: Int = 30, model: AppModel, done: @escaping (String) -> Void) {
        if on != nil { stop(model); return }
        again = { [weak self] in self?.toggle(tag, locale: locale, raw: raw, shadow: shadow, limit: limit, model: model, done: done) }
        #if DEBUG
        // simulator test without a mic: launch with SHADOW_STUB="それ" (what it "hears")
        if shadow, let st = ProcessInfo.processInfo.environment["SHADOW_STUB"] {
            finish = done; live = ""; err = ""; on = tag; seconds = 0; self.limit = limit
            // build 61: like the real mic, it keeps going until 「講完」 or the safety limit
            let begun = Date()
            pause = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled, let self, self.on == tag else { return }
                    let t = Date().timeIntervalSince(begun)
                    self.seconds = Int(t)
                    if t > 1.5 { self.live = st }
                    if t >= Double(limit) { self.stop(model); return }
                }
            }
            return
        }
        #endif
        Task {
            if !asked {
                if let e = await SpeechInput.askPermission() { live = e; errTag = tag; err = e; return }
                asked = true
            }
            model.stopMic()
            model.speaker.stop()
            live = ""
            err = ""
            lastWav = nil
            seconds = 0
            self.limit = limit
            finish = done
            model.speech.capture = shadow && AzurePron.available ? PCM16k() : nil
            let begun = Date()
            let a = Activity()
            if shadow {
                model.speech.onLevel = { p in
                    // the first few readings are the room; speech is clearly louder than that
                    if a.samples < 4 { a.floor = max(a.floor, p); a.samples += 1; return }
                    if p > max(0.06, a.floor * 2.5) { a.lastSound = Date(); a.spoke = true }
                }
            }
            do {
                try model.speech.start(locale: locale, raw: raw, continuous: shadow, onText: { [weak self] t in
                    guard let self, self.on == tag else { return }
                    if shadow {
                        if t != self.live { a.lastSound = Date(); a.spoke = true }
                        self.live = t
                        return
                    }
                    self.live = t
                    self.pause?.cancel()
                    self.pause = Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 1_800_000_000)
                        guard !Task.isCancelled else { return }
                        self?.stop(model)
                    }
                }, onEnd: { [weak self] _ in
                    guard let self, self.on == tag else { return }
                    self.stop(model)
                })
                on = tag
                if shadow {
                    pause = Task { [weak self] in
                        while !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 100_000_000)
                            // a cancelled loop (取消／重錄) must not touch the next recording
                            guard !Task.isCancelled, let self, self.on == tag else { return }
                            let t = Date().timeIntervalSince(begun)
                            if Int(t) != self.seconds { self.seconds = Int(t) }
                            // only the safety limit; the user taps 「講完」 (build 61)
                            if t >= Double(limit) {
                                self.stop(model)
                                return
                            }
                        }
                    }
                }
            } catch {
                model.speech.onLevel = nil
                live = L("開唔到咪：\(error.localizedDescription)")
                errTag = tag; err = live
            }
        }
    }

    /// when the mic last heard speech
    private final class Activity {
        var lastSound = Date()
        var spoke = false
        var floor: Float = 0
        var samples = 0
    }

    /// build 62 (取消): stop and throw the try away — nothing is scored or sent
    func cancel(_ model: AppModel) {
        guard on != nil else { return }
        pause?.cancel()
        model.speech.onLevel = nil
        model.speech.stop()
        model.speech.capture = nil
        lastWav = nil
        finish = nil
        on = nil
        live = ""
        seconds = 0
    }

    /// build 62 (重錄): throw the try away and start recording again at once
    func redo(_ model: AppModel) {
        let a = again
        cancel(model)
        a?()
    }

    func stop(_ model: AppModel) {
        guard on != nil else { return }
        pause?.cancel()
        model.speech.onLevel = nil
        let t = model.speech.stop()
        lastWav = model.speech.capture?.wav
        model.speech.capture = nil
        on = nil
        let f = finish
        finish = nil
        f?(t.isEmpty ? live.trimmingCharacters(in: .whitespacesAndNewlines) : t)
    }
}

struct PrepView: View {
    @EnvironmentObject var model: AppModel
    /// this page is on screen (it stays alive while swiped away)
    var visible = true
    var onClose: () -> Void = {}
    var onNext: () -> Void = {}
    @StateObject private var mic = PrepMic()
    @State private var q = ""
    @State private var busy = false
    @State private var msg = ""
    @State private var cur: PrepItem?
    @State private var saved: [PrepItem] = Prep.load()
    @State private var feedback: [String: ShadowOutcome] = [:]
    @State private var confirmDelete: PrepItem?
    private let accent = Theme.accent(.hk)
    @FocusState private var typing: Bool
    @State private var viewH: CGFloat = 0

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("主題：\(Prep.topicLabel)（喺翻譯頁上面揀）") + (UserDefaults.standard.str(K.note, "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : L("　＋補充資料")))
                            .font(.caption).foregroundStyle(Theme.muted)
                        TextField(L("你想問日本人乜嘢？例如：呢款有冇其他顏色？可唔可以留貨？"), text: $q, axis: .vertical)
                            .lineLimit(2...5)
                            .focused($typing)
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                        HStack(spacing: 8) {
                            Button {
                                mic.toggle("q", locale: Me.lang.locale, model: model) { t in
                                    if t.isEmpty { msg = L("聽唔到，再試一次或者打字。") } else { q = t; msg = "" }
                                }
                            } label: {
                                Label(mic.on == "q" ? L("講完撳我") : L("講廣東話"), systemImage: mic.on == "q" ? "stop.fill" : "mic.fill")
                                    .padding(.horizontal, 14).frame(height: 44)
                                    .background(mic.on == "q" ? Color.yellow.opacity(0.85) : Theme.card, in: Capsule())
                                    .foregroundStyle(mic.on == "q" ? .black : .white)
                            }
                            Button { typing = false; Task { await go() } } label: {
                                Text(busy ? L("準備緊…（大約 10–30 秒）") : L("準備日文講法"))
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity).frame(height: 44)
                                    .background(accent, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .disabled(busy)
                        }
                        if mic.on == "q", !mic.live.isEmpty { Text(mic.live).font(.subheadline).foregroundStyle(.yellow) }
                        if !msg.isEmpty { Text(msg).font(.footnote).foregroundStyle(Theme.warn) }

                        if let c = cur { result(c).id("result") }

                        Text(L("已儲存（離線都睇得）")).font(.headline).padding(.top, 8)
                        if saved.isEmpty {
                            Text(L("未有。準備好之後撳「儲存」。")).font(.footnote).foregroundStyle(Theme.muted)
                        }
                        ForEach(saved) { it in
                            HStack {
                                Button {
                                    cur = it; q = it.q; feedback = [:]
                                    withAnimation { proxy.scrollTo("result", anchor: .top) }
                                } label: {
                                    Text("\(it.q)（\(it.topic)）").lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12).frame(height: 42)
                                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                                        .foregroundStyle(.white)
                                }
                                Button { confirmDelete = it } label: {
                                    Image(systemName: "trash").frame(width: 42, height: 42)
                                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                                        .foregroundStyle(Theme.muted)
                                }
                                .accessibilityLabel(L("刪除"))
                            }
                        }
                    }
                    .padding(16)
                    // fill the screen, so a tap on any empty spot closes the keyboard (buttons still get their own taps)
                    .frame(maxWidth: .infinity, minHeight: viewH, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewH = $0 }
                .scrollDismissesKeyboard(.interactively)
                // our own 完成 bar above the keyboard (the system keyboard toolbar does not show inside the page view)
                .safeAreaInset(edge: .bottom) {
                    if typing {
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
                .onChange(of: cur?.id) { _, _ in withAnimation { proxy.scrollTo("result", anchor: .top) } }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(L("會話準備"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { close() } }
                ToolbarItem(placement: .topBarTrailing) { Button(L("語音對話練習 ›")) { mic.stop(model); onNext() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 3) {
                        Text(L("會話準備")).font(.headline)
                        PageDots(page: 1)
                    }
                }
            }
            .alert(L("刪除「\(confirmDelete?.q ?? "")」？"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
                Button(L("刪除"), role: .destructive) {
                    if let it = confirmDelete { saved.removeAll { $0.id == it.id }; Prep.store(saved) }
                    confirmDelete = nil
                }
                Button(L("取消"), role: .cancel) { confirmDelete = nil }
            }
        }
        .onDisappear { mic.cancel(model) }
        .onChange(of: visible) { _, v in if !v { mic.stop(model) } }
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.environment["PREP_STUB"] == "1", cur == nil {
                q = L("呢款有冇其他顏色？")
                Task { await go() }
            }
            #endif
        }
    }

    private func close() { mic.stop(model); onClose() }

    private func go() async {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { msg = L("請先打或者講你想問乜。"); return }
        guard !busy else { return }
        busy = true; msg = ""
        defer { busy = false }
        do {
            let raw: String
            #if DEBUG
            if ProcessInfo.processInfo.environment["PREP_STUB"] == "1" { raw = Prep.stub } else {
                raw = try await Claude.stream(Prep.prompt(text), model: UserDefaults.standard.str(K.model, "claude-opus-5-5"), effort: "medium", onText: { _ in })
            }
            #else
            raw = try await Claude.stream(Prep.prompt(text), model: UserDefaults.standard.str(K.model, "claude-opus-5-5"), effort: "medium", onText: { _ in })
            #endif
            cur = PrepItem(q: text, topic: Prep.topicLabel, data: await Prep.withReadings(try Prep.parse(raw)))
            feedback = [:]
        } catch {
            msg = L("準備唔到：\(error.localizedDescription)")
        }
    }

    @ViewBuilder private func result(_ c: PrepItem) -> some View {
        let isSaved = saved.contains { $0.id == c.id }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("「\(c.q)」— \(c.topic)").font(.footnote).foregroundStyle(Theme.muted)
                Spacer()
                Button {
                    guard !isSaved else { return }
                    saved.insert(c, at: 0); Prep.store(saved)
                } label: {
                    Label(isSaved ? L("已儲存") : L("儲存"), systemImage: isSaved ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(.bordered)
            }
            Text(L("建議問法")).font(.headline)
            ForEach(Array(c.data.ask.enumerated()), id: \.offset) { i, a in
                card(a, key: "a\(i)", tag: a.style.map(Lv), practice: true)
            }
            if let rs = c.data.replies, !rs.isEmpty {
                Text(L("對方可能嘅回答")).font(.headline).padding(.top, 6)
                ForEach(Array(rs.enumerated()), id: \.offset) { i, r in
                    VStack(alignment: .leading, spacing: 6) {
                        card(r.line, key: "r\(i)", tag: nil, practice: false, plain: true)
                        if let n = r.next, !n.ja.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L("你可以接住講：")).font(.caption).foregroundStyle(Theme.muted)
                                card(n, key: "n\(i)", tag: nil, practice: true, plain: true)
                            }
                            .padding(.leading, 10)
                            .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 3) }
                        }
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            if let vs = c.data.vocab, !vs.isEmpty {
                Text(L("重要生字")).font(.headline).padding(.top, 6)
                ForEach(Array(vs.enumerated()), id: \.offset) { i, v in
                    card(v.line, key: "v\(i)", tag: nil, practice: false, use: false)
                }
            }
        }
    }

    private func card(_ l: PrepLine, key: String, tag: String?, practice: Bool, plain: Bool = false, use: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let tag, !tag.isEmpty {
                Text(tag).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.accent(.jp).opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
            }
            RubyText(text: l.ja, rb: l.readings, size: 21, color: .white)
            if !l.yue.isEmpty { Text(Strs.script(l.yue)).font(.subheadline).foregroundStyle(Theme.muted) }
            // wraps onto a second line instead of scrolling sideways, so a swipe always turns the page
            Flow(spacing: 6) {
                    small(L("播放"), icon: "play.fill") { model.speaker.speak(l.ja, side: .jp, lang: .ja) }
                    small(L("慢速播放"), icon: "tortoise") { model.speaker.speak(l.ja, side: .jp, lang: .ja, rate: Float(UserDefaults.standard.num(K.rate, 0.5)) * 0.6) }
                    if practice {
                        small(Shadow.button(mic.on == key, again: feedback[key] != nil), icon: Shadow.icon(mic.on == key), on: mic.on == key) {
                            feedback[key] = nil
                            mic.toggle(key, locale: "ja-JP", raw: true, shadow: true, model: model) { said in
                                feedback[key] = ShadowOutcome(text: L("評分中…"))
                                let wav = mic.lastWav
                                Task { feedback[key] = await Shadow.assess(said: said, wav: wav, ja: l.ja, readings: l.readings) }
                            }
                        }
                        if mic.on == key {
                            small(L("取消"), icon: "xmark") { mic.cancel(model) }
                            small(L("重錄"), icon: "arrow.counterclockwise") { mic.redo(model) }
                        }
                    }
                    if use { small(L("拎去用")) { model.usePrepared(l); close() } }
            }
            if mic.on == key {
                Text(Shadow.status(mic)).font(.footnote).foregroundStyle(.yellow)
            } else if !mic.err.isEmpty, mic.errTag == key, feedback[key] == nil {
                Text(mic.err).font(.footnote).foregroundStyle(Theme.warn)
            } else if let f = feedback[key] {
                ShadowResultView(o: f, ja: l.ja, readings: l.readings, size: 21)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(plain ? 0 : 12)
        .background(plain ? Color.clear : Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func small(_ t: String, icon: String? = nil, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        CourseChip(t: t, icon: icon, on: on, action: action)
    }
}

/// lays buttons out in rows, wrapping to the next row when one is full
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > w { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > b.minX && x + s.width > b.maxX { x = b.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}
