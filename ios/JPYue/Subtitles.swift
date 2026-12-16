import SwiftUI
import UIKit
import AVFoundation

struct SubLine: Identifiable, Equatable {
    let id = UUID()
    var src: String
    var out = ""
}

/// Live subtitles: keeps listening in one language and translates piece by piece. No voice readout.
@MainActor
final class SubtitleModel: ObservableObject {
    @Published var lines: [SubLine] = []
    @Published var partial = ""
    @Published var running = false
    @Published var note = ""
    /// what the mic is doing, always shown while running
    @Published var status = ""
    @Published var level: Float = 0
    @AppStorage("subSrc") var srcRaw = "ja"
    @AppStorage("subDst") var dstRaw = "yue"
    var src: Lang { Lang(rawValue: srcRaw) ?? .ja }
    var dst: Lang { Lang(rawValue: dstRaw) ?? .yue }

    private let speech = SpeechInput()
    /// how much of the recognizer's text is already sent for translation
    private var used = 0
    private var full = ""
    /// the recognizer's text that was already sent, to notice when it starts a fresh text after a pause
    private var sentText = ""
    private var pauseTask: Task<Void, Never>?
    private var queue: [UUID] = []
    private var working = false
    private let d = UserDefaults.standard
    private var starting = false
    /// when the current recognizer started, and whether it heard anything
    private var startedAt = Date()
    private var heard = false
    private var quickEnds = 0
    private var loudAt = Date.distantPast
    private var watch: Task<Void, Never>?
    private var interruption: NSObjectProtocol?

    init() {
        speech.onLevel = { [weak self] p in
            guard let self else { return }
            self.level = p
            if p > 0.02 { self.loudAt = Date() }
        }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let t = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            Task { @MainActor in
                guard let self, self.running else { return }
                if t == .began { self.status = "俾電話或者其他 app 打斷咗，等緊…" }
                if t == .ended { self.status = "重新開始收音…"; self.listen() }
            }
        }
    }

    func toggle() { running || starting ? stop() : start() }

    func start() {
        starting = true
        note = ""
        status = "準備緊咪…"
        Task {
            if let err = await SpeechInput.askPermission() { note = err; status = ""; starting = false; return }
            guard starting else { return }
            starting = false
            running = true
            quickEnds = 0
            UIApplication.shared.isIdleTimerDisabled = true
            listen()
            watchdog()
        }
    }

    /// keep the status line honest: listening, hearing sound but no words, or hearing nothing
    private func watchdog() {
        watch?.cancel()
        watch = Task { [weak self] in
            while let self, self.running, !Task.isCancelled {
                let quiet = Date().timeIntervalSince(self.loudAt)
                let since = Date().timeIntervalSince(self.startedAt)
                if quiet > 6 {
                    self.status = "咪收唔到聲：將電話放近啲個喇叭，或者開大聲啲"
                } else if !self.heard && since > 6 {
                    self.status = "聽到聲，但認唔到\(self.src.label)：檢查下上面揀嘅語言啱唔啱"
                } else {
                    self.status = "收緊音（\(self.src.label)）"
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func stop() {
        starting = false
        watch?.cancel()
        status = ""
        level = 0
        guard running else { return }
        running = false
        pauseTask?.cancel()
        commit(all: true)
        speech.stop()
        partial = ""
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func listen() {
        used = 0
        full = ""
        sentText = ""
        startedAt = Date()
        heard = false
        loudAt = Date()
        let loc = src.locale
        do {
            try speech.start(locales: [loc], subtitles: true, onText: { [weak self] t in
                guard let self, self.running else { return }
                let new = t[loc] ?? ""
                if !new.isEmpty { self.heard = true; self.quickEnds = 0 }
                // after a pause the recognizer often starts its text again from empty instead of adding on:
                // then nothing of the new text has been sent yet
                if self.used > 0 { self.resync(new) }
                self.full = new
                self.partial = self.pending
                self.armPause()
                // long piece with a sentence end: send it now without waiting for a pause
                if self.pending.count > 60 { self.commit(all: false) }
            }, onEnd: { [weak self] err in
                guard let self, self.running else { return }
                // the recognizer stops now and then (time limit, error): keep what we have and start again
                self.commit(all: true)
                // ending again and again straight away without a word: it isn't working, say so instead of looping
                if !self.heard && Date().timeIntervalSince(self.startedAt) < 3 { self.quickEnds += 1 }
                if self.quickEnds >= 3 {
                    self.stop()
                    self.note = "語音識別開唔到：\(err ?? "冇回應")。試下關咗字幕再開，或者去 iPhone 設定 → 一般 → 鍵盤，開「啟用聽寫」"
                    return
                }
                if let err { self.note = "語音識別：\(err)，重新開始緊" }
                Task { try? await Task.sleep(nanoseconds: 300_000_000); if self.running { self.listen() } }
            })
        } catch {
            stop()
            note = "開唔到咪：\(error.localizedDescription)"
        }
    }

    private static let skip = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    private var pending: String {
        guard full.count > used else { return "" }
        let rest = String(full.dropFirst(used)).drop { c in c.unicodeScalars.allSatisfy { Self.skip.contains($0) } }
        return String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// letters and digits only, so punctuation or spacing the recognizer adds or changes later doesn't matter
    private static func norm(_ s: String) -> [Character] {
        s.filter { c in c.unicodeScalars.allSatisfy { !skip.contains($0) } }.map { $0 }
    }

    /// The recognizer keeps rewriting what it already gave (punctuation, a word fixed, ぁ → あ).
    /// Find where the part already sent ends in the new text, instead of trusting a character count,
    /// so the same sentence is never sent twice.
    private func resync(_ new: String) {
        let sent = Self.norm(sentText)
        let anchor = Array(sent.suffix(12))
        let raw = Array(new)
        // normalized position -> raw position
        var map: [Int] = []
        var nn: [Character] = []
        for (i, c) in raw.enumerated() where c.unicodeScalars.allSatisfy({ !Self.skip.contains($0) }) { nn.append(c); map.append(i) }
        if anchor.count >= 4, let end = Self.lastMatch(anchor, in: nn) ?? Self.lastMatch(Array(anchor.suffix(6)), in: nn) {
            used = map[end - 1] + 1
        } else if nn.count < sent.count / 2 {
            // a fresh text after a pause: nothing of it was sent yet
            used = 0
            sentText = ""
        } else {
            // can't place it: skip ahead rather than repeat
            used = min(max(used, 0), raw.count)
        }
    }

    /// end index (exclusive) of the last place `a` appears in `b`
    private static func lastMatch(_ a: [Character], in b: [Character]) -> Int? {
        guard !a.isEmpty, b.count >= a.count else { return nil }
        var i = b.count - a.count
        while i >= 0 {
            if Array(b[i..<(i + a.count)]) == a { return i + a.count }
            i -= 1
        }
        return nil
    }

    private func armPause() {
        pauseTask?.cancel()
        pauseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            self?.commit(all: true)
        }
    }

    /// all: send everything new; otherwise only up to the last sentence end
    private func commit(all: Bool) {
        let p = pending
        guard !p.isEmpty else { return }
        var piece = p
        if !all {
            guard let end = p.lastIndex(where: { "。？！?!.".contains($0) }) else { return }
            piece = String(p[...end])
        }
        // count what was used in the recognizer's own text, including leading spaces we trimmed
        let rest = String(full.dropFirst(used))
        let lead = rest.count - rest.drop(while: { c in c.unicodeScalars.allSatisfy { Self.skip.contains($0) } }).count
        used += lead + piece.count
        sentText = String(full.prefix(used))
        partial = pending
        let src = piece.trimmingCharacters(in: Self.skip.subtracting(CharacterSet(charactersIn: "。？！?!.")))
        // last guard: a piece already shown in the last few lines is not shown again
        let recent = Self.norm(lines.suffix(4).map(\.src).joined())
        let mine = Self.norm(src)
        if mine.isEmpty || (mine.count >= 4 && Self.lastMatch(mine, in: recent) != nil) { return }
        let line = SubLine(src: src)
        lines.append(line)
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
        queue.append(line.id)
        next()
    }

    private func next() {
        guard !working, !queue.isEmpty else { return }
        working = true
        let id = queue.removeFirst()
        guard let i = lines.firstIndex(where: { $0.id == id }) else { working = false; next(); return }
        let text = lines[i].src
        let ctx = lines[..<i].suffix(12).map { $0.src }
        let prompt = Claude.subtitlePrompt(src: src, dst: dst, text: text, context: Array(ctx))
        Task {
            do {
                _ = try await Claude.stream(prompt, model: d.str(K.model, "claude-opus-5-5"), effort: "low") { t in
                    if let j = self.lines.firstIndex(where: { $0.id == id }) { self.lines[j].out = t }
                }
            } catch {
                if let j = lines.firstIndex(where: { $0.id == id }) { lines[j].out = "（翻譯失敗：\(error.localizedDescription)）" }
            }
            working = false
            next()
        }
    }

    func clear() { lines = [] }

    var transcript: String {
        lines.map { $0.src + "\n" + $0.out }.joined(separator: "\n\n")
    }
}

struct SubtitleView: View {
    @StateObject private var m = SubtitleModel()
    /// this page is on screen (it stays alive while swiped away)
    var visible = true
    var onBack: () -> Void = {}
    var onNext: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            // page buttons in the top corners, like the other pages; the languages on their own row below
            HStack {
                PageButton(title: "會話準備", forward: false) { m.stop(); onBack() }
                Spacer()
                PageButton(title: "學日文", forward: true) { m.stop(); onNext() }
            }
            .padding(.horizontal, 14).padding(.top, 10)
            HStack(spacing: 10) {
                langMenu($m.srcRaw)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(Theme.muted)
                langMenu($m.dstRaw)
                Spacer()
                if !m.lines.isEmpty {
                    ShareLink(item: m.transcript) {
                        Image(systemName: "square.and.arrow.up").frame(width: 36, height: 36)
                            .background(Theme.card, in: Circle()).foregroundStyle(.white)
                    }
                    Button { m.clear() } label: {
                        Image(systemName: "trash").frame(width: 36, height: 36)
                            .background(Theme.card, in: Circle()).foregroundStyle(Theme.muted)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if m.lines.isEmpty && !m.running {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("字幕模式").font(.title3.weight(.semibold))
                                Text("撳下面個掣開始，app 會一直聽，逐段翻譯做字幕，唔會讀出。")
                                Text("聽 podcast：用電話喇叭或者另一部機播。戴住耳機播嘅話，咪聽唔到。")
                            }
                            .font(.subheadline).foregroundStyle(Theme.muted)
                            .padding(.top, 40)
                        }
                        ForEach(m.lines) { l in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(l.out.isEmpty ? "…" : l.out)
                                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                                Text(l.src).font(.footnote).foregroundStyle(Theme.faint)
                            }
                            .textSelection(.enabled)
                            .id(l.id)
                        }
                        if !m.partial.isEmpty {
                            Text(m.partial).font(.body).foregroundStyle(Theme.muted).id("partial")
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 18)
                }
                .onChange(of: m.lines) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: m.partial) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }

            if !m.status.isEmpty {
                HStack(spacing: 8) {
                    // mic level, so you can see it hears something
                    Capsule().fill(Theme.muted.opacity(0.3)).frame(width: 60, height: 6)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.green).frame(width: CGFloat(min(1, m.level * 4)) * 60, height: 6)
                        }
                    Text(m.status).font(.caption).foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
            }
            if !m.note.isEmpty {
                Text(m.note).font(.caption).foregroundStyle(Theme.warn).padding(.horizontal)
            }
            Button { m.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: m.running ? "stop.fill" : "captions.bubble.fill")
                    Text(m.running ? "停止" : (m.status.isEmpty ? "開始字幕" : "準備緊…"))
                }
                .font(.headline)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background(m.running ? Color.red : Theme.accent(.jp), in: Capsule())
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .background(Theme.surface.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onDisappear { m.stop() }
        .onChange(of: visible) { _, v in if !v { m.stop() } }
        .overlay(alignment: .bottom) { PageDots(page: 2).padding(.bottom, 2) }
    }

    private func langMenu(_ b: Binding<String>) -> some View {
        Menu {
            ForEach(Lang.allCases) { l in
                Button { if !m.running { b.wrappedValue = l.rawValue } } label: {
                    if l.rawValue == b.wrappedValue { Label(l.label, systemImage: "checkmark") } else { Text(l.label) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(Lang(rawValue: b.wrappedValue)?.label ?? "")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).frame(height: 36)
            .background(Theme.card, in: Capsule())
            .foregroundStyle(.white)
        }
        .disabled(m.running)
    }
}
