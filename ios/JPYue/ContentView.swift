import SwiftUI

@main
struct JPYueApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .task { Server.warmUp() }
        }
    }
}

// MARK: theme
enum Theme {
    static let bg = Color(red: 0.043, green: 0.047, blue: 0.063)        // whole screen
    static let surface = Color(red: 0.075, green: 0.082, blue: 0.106)   // each half
    static let card = Color(red: 0.118, green: 0.125, blue: 0.161)      // message cards, input
    static let muted = Color(white: 0.62)
    static let faint = Color(white: 0.42)
    static let warn = Color(red: 1.0, green: 0.74, blue: 0.30)
    static func accent(_ s: Side) -> Color {
        s == .jp ? Color(red: 0.42, green: 0.52, blue: 1.0) : Color(red: 1.0, green: 0.50, blue: 0.36)
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(K.flat) private var flat = false
    @AppStorage(K.speak) private var autoSpeak = true
    @AppStorage(K.topic) private var topic = "general"
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var showDict = ProcessInfo.processInfo.environment["DICT_QUERY"] != nil
    @Environment(\.scenePhase) private var scenePhase
    /// 0 = translator, 1 = 會話準備; swipe left/right between them (build 22)
    @State private var page = Friend.stubbed ? 4 : ProcessInfo.processInfo.environment["COURSE_STUB"] == "1" ? 3 : ProcessInfo.processInfo.environment["LEARN_STUB"] == "1" ? 2 : ProcessInfo.processInfo.environment["PREP_STUB"] == "1" ? 1 : 0
    /// build 42: the app opens on 主頁 (unless 「開 App 直接去翻譯頁」 is on, or a debug stub picks a page)
    @State private var home = !UserDefaults.standard.bool(forKey: K.openTranslator)
        && !["COURSE_STUB", "LEARN_STUB", "PREP_STUB", "FRIEND_STUB"].contains { ProcessInfo.processInfo.environment[$0] == "1" }

    /// build 45: every page redraws in the new language / script when they change in 設定
    @AppStorage(K.myLang) private var myLang = ""
    @AppStorage(K.script) private var script = ""
    @AppStorage(K.mandarin) private var mandarin = ""

    var body: some View {
        ZStack {
            Group {
                if home {
                    HomeView(open: open, history: { showHistory = true }, settings: { showSettings = true }, dict: { showDict = true })
                        .transition(.move(edge: .leading))
                } else {
                    pages.transition(.move(edge: .trailing))
                }
            }
            .id(myLang + script + mandarin)
        }
        .onChange(of: myLang) { _, _ in model.stopMic(); model.speaker.stop() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHistory) { HistoryView() }
        .fullScreenCover(isPresented: $showDict) { DictView() }
        .onChange(of: scenePhase) { _, ph in if ph == .active { model.jumpToEnd += 1 } }
        .onAppear { if Server.needsKey && page == 0 && !home { showSettings = true } }
    }

    /// from 主頁 to a page
    private func open(_ p: Int) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { page = p }
        withAnimation(.easeOut(duration: 0.25)) { home = false }
        if p == 0 {
            model.jumpToEnd += 1
            if Server.needsKey { showSettings = true }
        }
    }

    /// back to 主頁: stop the mic, any voice and the keyboard first
    private func goHome() {
        model.stopMic()
        model.speaker.stop()
        hideKeyboard()
        withAnimation(.easeOut(duration: 0.25)) { home = true }
    }

    private var pages: some View {
        TabView(selection: $page) {
            translator.tag(0)
            PrepView(visible: page == 1, onClose: goHome, onNext: { go(2) }).tag(1)
            // build 63: the 字幕 page is gone (Keith: it didn't work well enough)
            LearnView(visible: page == 2, onBack: goHome, onNext: { go(3) }).tag(2)
            CourseView(visible: page == 3, onBack: goHome).tag(3)
            // build 67: last, so the pages before it keep their order and buttons
            FriendView(visible: page == 4, onBack: goHome).tag(4)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // the pages stop at the safe area: fill above and below them like before (dark top, my half's colour at the bottom)
        .background(VStack(spacing: 0) { Theme.bg; Theme.surface }.ignoresSafeArea())
        .onChange(of: page) { _, p in
            // leaving a page stops its mic and any voice
            model.stopMic()
            hideKeyboard()
            if p == 0 { model.jumpToEnd += 1 }
        }
        .onAppear { if Server.needsKey && page == 0 { showSettings = true } }
    }

    /// close the keyboard first and turn the page a moment later: turning while the keyboard is still going away
    /// leaves the page view out of step with `page`, and the page buttons then stop working
    private func go(_ p: Int) {
        let typing = UIResponder.isTyping
        hideKeyboard()
        if typing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { turn(to: p) }
        } else {
            turn(to: p)
        }
    }

    /// The page buttons only point at another page, so `page == p` means the page view and `page` fell out of
    /// step (it still happens after the keyboard was up, build 32): step `page` off and back on so it moves.
    private func turn(to p: Int) {
        guard page == p else { withAnimation { page = p }; return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { page = p == 0 ? 1 : p - 1 }
        DispatchQueue.main.async { withAnimation { page = p } }
    }

    private func hideKeyboard() { UIApplication.shared.hideKeyboard() }

    private var translator: some View {
        VStack(spacing: 0) {
            // build 42: upside down, the other person's mic sits top-left: keep a strip above it for 「‹ 主頁」
            HalfView(side: .jp)
                .padding(.bottom, flat || model.topTyping ? 0 : 50)
                .rotationEffect(.degrees(flat || model.topTyping ? 0 : 180))
            controls
            HalfView(side: .hk)
        }
        .background(Theme.bg.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            PageButton(title: L("會話準備"), forward: true) { go(1) }.padding(.trailing, 14).padding(.top, 10)
        }
        .overlay(alignment: .topLeading) {
            PageButton(title: L("主頁"), forward: false) { goHome() }.padding(.leading, 14).padding(.top, 10)
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                iconToggle(autoSpeak ? "speaker.wave.2.fill" : "speaker.slash", on: autoSpeak) { autoSpeak.toggle() }
                iconToggle("arrow.up.arrow.down", on: !flat) { flat.toggle() }
                Menu {
                    Picker(L("主題"), selection: $topic) {
                        ForEach(Topics.list, id: \.id) { Text($0.label).tag($0.id) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "tag")
                        Text(Topics.list.first { $0.id == topic }?.label ?? L("主題")).lineLimit(1)
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 12).frame(height: 34)
                    .background(Theme.card, in: Capsule())
                    .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                iconToggle("clock.arrow.circlepath", on: false) { showHistory = true }
                iconToggle("plus.bubble", on: false) { model.clear() }
                iconToggle("gearshape", on: false) { showSettings = true }
            }
            if !model.note.isEmpty {
                Text(model.note).font(.caption).foregroundStyle(Theme.warn)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Theme.bg)
        .overlay(alignment: .bottom) { PageDots(page: 0).offset(y: 1) }
    }

    private func iconToggle(_ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 34, height: 34)
                .background(on ? Color.white.opacity(0.16) : Theme.card, in: Circle())
                .foregroundStyle(on ? .white : Theme.muted)
        }
    }
}

struct HalfView: View {
    let side: Side
    @EnvironmentObject var model: AppModel
    @State private var input = ""
    @State private var focused = false
    @State private var editFocused = false
    /// the in-app keyboard is open: "input" for the text box, "edit" for fixing a line
    @State private var soft: String?
    /// the other person's half uses the in-app keyboard, facing them (not for Cantonese, which is me)
    private var useSoft: Bool { false }  // in-app keyboard cancelled (build 15): back to the system keyboard
    @State private var editing: Msg?
    @State private var editText = ""
    @State private var editField = "src"

    private var accent: Color { Theme.accent(side) }
    // read so the view redraws when either side's language changes
    @AppStorage(K.capSize) private var capSize = 13.0
    @AppStorage(K.flat) private var flatHeader = false
    @AppStorage(K.myLang) private var myLang = ""
    @AppStorage(K.script) private var script = ""
    private var sl: Lang { _ = myLang; _ = script; return side.lang }
    /// show kana over a Japanese text to someone who does not speak Japanese
    private func ruby(_ text: String, isJa: Bool, _ m: Msg, size: CGFloat, white: CGFloat) -> some View {
        Group {
            if isJa && sl != .ja {
                RubyText(text: text, rb: m.rb, size: size, color: UIColor(white: white, alpha: 1))
            } else {
                Text(text).font(.subheadline).foregroundStyle(Color(white: white))
            }
        }
    }
    private var recording: Bool { model.active == side }

    var body: some View {
        VStack(spacing: 10) {
            if soft == nil { header }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if model.history.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "text.bubble").font(.title2)
                                Text(side.empty).font(.subheadline)
                            }
                            .foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity).padding(.top, 30)
                        }
                        ForEach(Array(model.history.enumerated()), id: \.element.id) { i, m in
                            row(m, last: i == model.history.count - 1)
                                .overlay { if editing?.id == m.id { RoundedRectangle(cornerRadius: 16).stroke(accent, lineWidth: 2) } }
                                .id(m.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.history) { _, h in
                    if let last = h.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
                // build 34: the list started at the top on opening the app and on coming back to this page,
                // because it only scrolled when a line was added. Now it also goes to the newest line then.
                .onAppear { toEnd(proxy) }
                .onChange(of: model.jumpToEnd) { _, _ in toEnd(proxy) }
                .onChange(of: editing?.id) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
                .onChange(of: soft) { _, _ in
                    if let id = editing?.id { proxy.scrollTo(id, anchor: .bottom) }
                    else if let last = model.history.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            if let t = model.live[side], !t.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "waveform").foregroundStyle(accent)
                    Text(t).font(.body).foregroundStyle(.white)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            // the editor sits below the list, not inside it (build 32): in the list, the keyboard coming up
            // shrank the list and the row with the field could scroll away, taking the keyboard with it
            if let m = editing { editor(m) } else { inputBar }
            if let s = soft {
                SoftKeyboard(lang: sl, text: s == "edit" ? $editText : $input, accent: accent,
                             onDone: { if s == "edit" { saveEdit() } else { send() } },
                             onHide: { if s == "edit" { editing = nil }; soft = nil },
                             onMic: { if s == "edit" { editing = nil }; soft = nil; model.tapMic(side) })
                    .padding(.horizontal, -10)
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
        .onChange(of: focused) { _, _ in reportTyping() }
        .onChange(of: editing) { _, _ in reportTyping() }
    }

    /// show the newest line, with no animation; again a moment later, once the lazy rows have their real heights
    private func toEnd(_ proxy: ScrollViewProxy) {
        guard editing == nil else { return }
        let go = { if let last = model.history.last { proxy.scrollTo(last.id, anchor: .bottom) } }
        DispatchQueue.main.async(execute: go)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: go)
    }

    /// the top half turns upright while the other person types, so they can take the phone and use the keyboard
    private func reportTyping() {
        if side == .jp { model.topTyping = !useSoft && (focused || editing != nil) }
    }

    private var header: some View {
        HStack {
            // build 45: the other person always speaks Japanese, I speak 「我嘅語言」 (設定): no picker here
            Text(sl.name)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(accent.opacity(0.18), in: Capsule())
                .foregroundStyle(accent)
            Spacer()
            HStack(spacing: 5) {
                if recording { Circle().fill(Color.red).frame(width: 7, height: 7) }
                Text(model.statusText(side))
            }
            .font(.caption).foregroundStyle(Theme.muted)
        }
        // when the top half is upright, its header sits under the "會話準備 ›" button: leave room for it
        .padding(.trailing, side == .jp && (flatHeader || model.topTyping) ? 120 : 0)
        .padding(.leading, side == .jp && (flatHeader || model.topTyping) ? 86 : 0)
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            if recording {
                Button { model.cancel(side) } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Theme.card, in: Circle())
                        .foregroundStyle(Theme.muted)
                }
            }
            // the other person can't type or edit: if it's wrong, they record again
            if side == .jp { Spacer() } else {
            HStack(spacing: 6) {
                if useSoft {
                    Button { soft = "input" } label: {
                        HStack(spacing: 1) {
                            Text(input.isEmpty ? side.placeholder : input)
                                .foregroundStyle(input.isEmpty ? Color(white: 0.45) : .white)
                                .lineLimit(1).truncationMode(.head)
                            if soft == "input" { Rectangle().fill(accent).frame(width: 2, height: 20) }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    LangField(text: $input, lang: sl, placeholder: side.placeholder, focused: $focused, onSubmit: send)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if !input.isEmpty {
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 26)).foregroundStyle(accent)
                    }
                }
            }
            .padding(.leading, 16).padding(.trailing, 8)
            .frame(height: 48)
            .background(Theme.card, in: Capsule())
            }
            Button { focused = false; soft = nil; model.tapMic(side) } label: {
                Image(systemName: recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 58, height: 58)
                    .background(recording ? Color.red : accent, in: Circle())
                    .foregroundStyle(.white)
                    .shadow(color: (recording ? Color.red : accent).opacity(0.45), radius: 10)
            }
        }
    }

    private func send() {
        let v = input
        input = ""
        focused = false
        soft = nil
        model.translate(side, v)
    }

    private func startEdit(_ m: Msg, _ field: String) {
        editField = field
        editText = field == "src" ? m.src : m.out
        editing = m
        if useSoft { soft = "edit" } else { editFocused = true }
    }

    private func saveEdit() {
        if let m = editing {
            let t = editText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                if editField == "src" { model.retranslate(m.id, src: t) } else { model.setOut(m.id, out: t) }
            }
        }
        editFocused = false
        soft = nil
        editing = nil
    }

    /// edit in place, in this half, with this side's keyboard
    private func editor(_ m: Msg) -> some View {
        // what was said is in this side's language; a translation shown here is too
        VStack(alignment: .leading, spacing: 10) {
            Text(editField == "src" ? sl.t("聞き取りを修正", "改返講咗乜", "Fix what was heard") : sl.t("翻訳を修正", "改翻譯", "Fix the translation"))
                .font(.caption.weight(.semibold)).foregroundStyle(accent)
            Group {
                if useSoft {
                    HStack(spacing: 1) {
                        Text(editText).foregroundStyle(.white).lineLimit(2).truncationMode(.head)
                        Rectangle().fill(accent).frame(width: 2, height: 20)
                        Spacer(minLength: 0)
                    }
                } else {
                    LangField(text: $editText, lang: sl, placeholder: "", focused: $editFocused, returnKey: .done, onSubmit: saveEdit)
                }
            }
                .frame(maxWidth: .infinity, minHeight: 40)
                .padding(.horizontal, 12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Button(sl.t("やめる", "取消", "Cancel")) { editFocused = false; soft = nil; editing = nil }
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button(editField == "src" ? sl.t("再翻訳", "重新翻譯", "Translate again") : sl.t("保存", "儲存", "Save"), action: saveEdit)
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(accent, in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
    }

    private func iconButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Theme.muted)
                .frame(width: 30, height: 26)
        }
    }

    private func caption(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.system(size: capSize * 0.85, weight: .semibold)).foregroundStyle(Theme.faint)
            Text(text).font(.system(size: capSize)).foregroundStyle(Theme.muted)
        }
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill").font(.caption2)
            Text(text).font(.caption)
        }
        .foregroundStyle(Theme.warn)
    }

    @ViewBuilder
    private func row(_ m: Msg, last: Bool) -> some View {
        let mine = m.from == side
        if m.skipped == true {
            HStack(spacing: 6) {
                Image(systemName: "ellipsis.bubble").font(.caption2)
                Text("\(m.src)　" + sl.t("（相槌・翻訳なし）", "（應聲，已略過）", "(acknowledgement, skipped)")).font(.caption)
            }
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .center)
        } else if mine {
            // what I said: a tinted card on the right, translation small underneath
            VStack(alignment: .leading, spacing: 6) {
                Text(m.src).font(.body.weight(.medium)).foregroundStyle(.white)
                if !m.out.isEmpty { ruby(m.out, isJa: m.outLang == .ja, m, size: 15, white: 0.70) }
                if m.done && !m.guess.isEmpty {
                    warning(sl.t("聞き取りが不確か。たぶん：", "可能聽錯，AI 估你講：", "May be misheard. Probably: ") + m.guess)
                }
                if !m.yue.isEmpty { caption(L("回譯"), m.yue) }
                if !m.en.isEmpty { caption("EN", m.en) }
                if m.done {
                    HStack {
                        Spacer()
                        // recordings are only for me (the bottom side)
                        if side == .hk, let a = m.audio { iconButton("waveform") { model.speaker.playClip(a, side: side) } }
                        if side == .hk { iconButton("pencil") { startEdit(m, "src") } }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
            .padding(.leading, 40)
        } else {
            // the other person's words, translated big
            VStack(alignment: .leading, spacing: 6) {
                Text(m.out.isEmpty ? "…" : m.out)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(m.done ? .white : Theme.muted)
                ruby(m.src, isJa: m.srcLang == .ja, m, size: 15, white: 0.62)
                if m.done && !m.guess.isEmpty {
                    warning(sl.t("音声認識が不確かです", "對方講嘅可能聽錯：" + m.guess, "Speech may be misheard: " + m.guess))
                }
                if m.done && !m.out.isEmpty {
                    HStack(spacing: 4) {
                        Spacer()
                        if side == .hk, let a = m.audio { iconButton("waveform") { model.speaker.playClip(a, side: side) } }
                        iconButton("speaker.wave.2") { model.speaker.speak(m.out, side: side, lang: m.outLang, toOther: true) }
                        if side == .hk { iconButton("pencil") { startEdit(m, "out") } }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .leading) {
                if last { RoundedRectangle(cornerRadius: 2).fill(Theme.accent(side.other)).frame(width: 3).padding(.vertical, 14) }
            }
            .padding(.trailing, 24)
            .opacity(last ? 1 : 0.7)
        }
    }
}

/// 設定: how much of today's AI allowance this phone has used
struct UsageSection: View {
    @State private var usage: Server.Usage?
    @State private var err = ""

    var body: some View {
        Section {
            if let u = usage {
                LabeledContent(L("AI（翻譯、AI 老師）"), value: money(u.hkd, u.hkdLimit))
                LabeledContent(L("跟讀發音評分"), value: L("\(num(u.pronMin)) / \(num(u.pronMinLimit)) 分鐘"))
                if let t = u.total {
                    LabeledContent(L("全個 App 今日"), value: money(t.hkd, t.limit))
                    LabeledContent(L("全個 App 今個月"), value: "HK$" + String(format: "%.2f", t.month))
                }
                LabeledContent(L("機號"), value: u.device).textSelection(.enabled)
            } else if err.isEmpty { ProgressView() } else { Text(err).foregroundStyle(.secondary) }
        } header: { Text(L("今日用量")) } footer: { Text(L("到咗上限會自動停，日本時間半夜 12 點重新計。跟讀練習嘅錄音會傳去 Microsoft Azure 評發音。")) }
        .task {
            do { usage = try await Server.usage() } catch { err = error.localizedDescription }
        }
    }
    private func num(_ v: Double) -> String { String(format: v == v.rounded() ? "%.0f" : "%.1f", v) }
    private func money(_ a: Double, _ b: Double) -> String { "HK$" + String(format: "%.2f", a) + " / " + num(b) }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    @State private var apiKey = ""
    @State private var azureKey = ""
    @State private var azureRegion = ""
    @AppStorage(K.airpods) private var airpods = false
    @AppStorage(K.model) private var modelId = "claude-opus-5-5"
    @AppStorage(K.effort) private var effort = "high"
    @AppStorage(K.silence) private var silence = 3.0
    @AppStorage(K.rate) private var rate = 0.5
    @AppStorage(K.capSize) private var capSize = 13.0
    @AppStorage(K.record) private var record = true
    @AppStorage(K.openTranslator) private var openTranslator = false
    @AppStorage(K.extras) private var extras = true
    @AppStorage(K.myLang) private var myLang = Me.lang.rawValue
    @AppStorage(K.script) private var script = "hant"
    @AppStorage(K.mandarin) private var mandarin = "tw"
    @AppStorage(K.custom) private var custom = ""
    @AppStorage(K.note) private var note = ""
    @FocusState private var noteFocused: Bool

    var body: some View {
        NavigationStack {
          ScrollViewReader { proxy in
            Form {
                if Server.isOn {
                    UsageSection()
                } else {
                    Section {
                        SecureField("sk-ant-...", text: $apiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onAppear { apiKey = APIKey.value }
                            .onChange(of: apiKey) { _, v in APIKey.value = v }
                    } header: { Text("Anthropic API key") } footer: { Text(L("存喺 iPhone 嘅鑰匙圈（Keychain），只會直接傳去 Anthropic。")) }
                    Section {
                        SecureField(L("Azure Speech key"), text: $azureKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onAppear { azureKey = AzureKey.key }
                            .onChange(of: azureKey) { _, v in AzureKey.key = v }
                        HStack {
                            Text(L("地區（Region）"))
                            TextField("japaneast", text: $azureRegion).multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .onAppear { azureRegion = UserDefaults.standard.string(forKey: "azureRegion") ?? "" }
                                .onChange(of: azureRegion) { _, v in AzureKey.region = v }
                        }
                    } header: { Text(L("Azure 發音評估（跟讀練習）")) } footer: {
                        Text(L("填咗 key，跟讀練習會將錄音傳去 Microsoft Azure，逐個字對住原句評發音。key 存喺鑰匙圈。唔填就用 iPhone 內置辨識評分。"))
                    }
                }
                Section {
                    // build 45: the other person always speaks Japanese; this is the user's own language
                    // build 50: one setting, four choices
                    Picker(L("語言"), selection: Binding(get: { _ = myLang; _ = script; _ = mandarin; return Me.choice },
                                                       set: { Me.choice = $0; myLang = Me.lang.rawValue; script = UserDefaults.standard.string(forKey: K.script) ?? "hant"; mandarin = UserDefaults.standard.string(forKey: K.mandarin) ?? "tw" })) {
                        ForEach(Me.Choice.allCases) { c in
                            Text(c.name + (c == .en ? "" : "　" + c.detail)).tag(c)
                        }
                    }
                } footer: { Text(L("對方一律講日文。翻譯、會話準備、語音對話練習都會用你揀嘅語言。")) }
                Section(L("翻譯")) {
                    Picker(L("翻譯模型"), selection: $modelId) {
                        Text(L("Claude Opus 5.5（最準）")).tag("claude-opus-5-5")
                        Text("Claude Sonnet 5.5").tag("claude-sonnet-5-5")
                        Text(L("Claude Haiku 5.5（最快最平）")).tag("claude-haiku-5-5")
                    }
                    Picker(L("思考程度"), selection: $effort) {
                        Text(L("最準（深入思考）")).tag("high")
                        Text(L("準確優先")).tag("medium")
                        Text(L("速度優先")).tag("low")
                    }
                    Toggle(myLang == "en" ? L("日文加五十音讀音，我講嘅句加回譯") : L("日文加五十音讀音，我講廣東話嘅句加回譯同英文對照"), isOn: $extras)
                }
                Section {
                    Toggle(L("開 App 直接去翻譯頁"), isOn: $openTranslator)
                } footer: {
                    Text(L("開咗：一開 App 就係翻譯頁，唔經主頁。熄咗（預設）：一開 App 係主頁，撳格仔去各個功能，每頁左上角「‹ 主頁」返嚟。"))
                }
                Section {
                    Toggle(L("有耳機都用喇叭讀出（俾對方聽）"), isOn: $airpods)
                } footer: {
                    Text(L("戴住耳機（AirPods 或有線）時，所有聲都喺耳機播。開咗呢個：喺翻譯頁，俾對方（上面）嘅日文翻譯會改喺電話喇叭讀出，俾你嘅照樣喺耳機。咪一律用電話本身嘅咪。"))
                }
                Section(L("講嘢")) {
                    Picker(L("停頓幾耐先翻譯"), selection: $silence) {
                        Text(L("1.5 秒")).tag(1.5)
                        Text(L("3 秒")).tag(3.0)
                        Text(L("5 秒")).tag(5.0)
                        Text(L("唔自動，自己撳停")).tag(0.0)
                    }
                    VStack(alignment: .leading) {
                        Text(L("讀出語速：\(rate < 0.42 ? L("慢") : rate > 0.56 ? L("快") : L("正常"))"))
                        HStack {
                            Text(L("慢")).font(.caption)
                            Slider(value: $rate, in: 0.3...0.65, step: 0.025)
                            Text(L("快")).font(.caption)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text(L("回譯同英文字體大小"))
                        HStack {
                            Text("A").font(.caption)
                            Slider(value: $capSize, in: 11...24, step: 1)
                            Text("A").font(.title3)
                        }
                        HStack(spacing: 6) {
                            Text(L("回譯")).font(.system(size: capSize * 0.85, weight: .semibold)).foregroundStyle(.secondary)
                            Text(L("我想買兩個")).font(.system(size: capSize))
                        }
                    }
                    Toggle(L("自動錄低每句原聲"), isOn: $record)
                    HStack {
                        Button(L("試聽日文")) { model.speaker.speak("こんにちは。翻訳アプリのテストです。", side: .jp, lang: .ja) }
                        Spacer()
                        Button(L("試聽\(Me.lang.label)")) {
                            let me = Me.lang
                            let t = me == .en ? "Hello, this is a test of the translator app." : me == .zh ? "你好，這是翻譯App的語音測試。" : "你好，呢個係翻譯App嘅試聲。"
                            model.speaker.speak(Strs.script(t), side: .hk, lang: me)
                        }
                    }.buttonStyle(.borderless)
                    Text(L("聲音：日文 \(model.speaker.voice(for: .ja)?.name ?? L("搵唔到"))　\(Me.lang.label) \(model.speaker.voice(for: Me.lang)?.name ?? L("搵唔到"))"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    TextField(L("例如：二手車買賣"), text: $custom)
                } header: { Text(L("自訂主題")) } footer: { Text(L("主題揀「自訂主題」先會用。")) }
                Section {
                    TextEditor(text: $note).frame(minHeight: 90).focused($noteFocused)
                } header: { Text(L("補充資料（可以唔填）")) } footer: { Text(L("品牌、產品名、店名、人名等，每次翻譯都會參考。")) }
                    .id("note")
                Section { NavigationLink(L("字典資料來源")) { DictAboutView() } }
                Section { Text(L("iOS 版") + " \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))").foregroundStyle(.secondary) }
            }
            // the box sat behind the keyboard while typing in it (build 33): bring it up once the keyboard is in
            .onChange(of: noteFocused) { _, f in
                if f { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { proxy.scrollTo("note", anchor: .center) } } }
            }
          }
            .navigationTitle(L("設定"))
            .scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
            .keyboardDoneButton()
        }
    }
}

/// which page is showing: the translator, or 會話準備 (swipe left/right); tap a dot to go there
struct PageDots: View {
    let page: Int
    static var names: [String] { [L("翻譯"), L("會話準備"), L("語音對話練習"), L("日文課程"), L("日文朋友")] }
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.names.count, id: \.self) { i in
                Capsule().fill(i == page ? Color.white.opacity(0.85) : Color.white.opacity(0.25))
                    .frame(width: i == page ? 14 : 6, height: 6)
            }
        }
        .accessibilityLabel(L("第 \(page + 1) 頁：\(Self.names[page])"))
    }
}

/// jump to the page on the left (‹ name) or on the right (name ›)
struct PageButton: View {
    let title: String
    var forward: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(forward ? "\(title) ›" : "‹ \(title)")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).frame(height: 34)
                .background(Theme.card, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.15)))
                .foregroundStyle(.white)
        }
    }
}

extension UIResponder {
    private static weak var found: UIResponder?
    @objc private func reportFirstResponder() { UIResponder.found = self }
    /// a text field has the keyboard now
    static var isTyping: Bool {
        found = nil
        UIApplication.shared.sendAction(#selector(reportFirstResponder), to: nil, from: nil, for: nil)
        return found is UITextField || found is UITextView
    }
}
