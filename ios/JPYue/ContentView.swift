import SwiftUI

@main
struct JPYueApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(K.flat) private var flat = false
    @AppStorage(K.speak) private var autoSpeak = true
    @AppStorage(K.topic) private var topic = "general"
    @AppStorage(K.key) private var apiKey = ""
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            HalfView(side: .jp)
                .background(Color(red: 0.05, green: 0.06, blue: 0.16))
                .rotationEffect(.degrees(flat ? 0 : 180))
            controls
            HalfView(side: .hk)
                .background(Color(red: 0.07, green: 0.07, blue: 0.08))
        }
        .background(Color.black)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onAppear { if apiKey.isEmpty { showSettings = true } }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Toggle("自動讀出", isOn: $autoSpeak).toggleStyle(.button)
                Toggle("唔反轉上半", isOn: $flat).toggleStyle(.button)
                Button("清除") { model.clear() }
                Menu {
                    Picker("主題", selection: $topic) {
                        ForEach(Topics.list, id: \.id) { Text($0.label).tag($0.id) }
                    }
                } label: {
                    Text(Topics.list.first { $0.id == topic }?.label ?? "主題").lineLimit(1)
                }
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .font(.footnote)
            if !model.note.isEmpty {
                Text(model.note).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(Color.black)
    }
}

struct HalfView: View {
    let side: Side
    @EnvironmentObject var model: AppModel
    @State private var input = ""
    @FocusState private var focused: Bool
    @State private var editing: Msg?
    @State private var editText = ""
    @State private var editField = "src"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(side.name).font(.headline)
                Spacer()
                Text(model.statusText(side)).font(.footnote).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if model.history.isEmpty {
                            Text(side.empty).foregroundStyle(.secondary)
                        }
                        ForEach(Array(model.history.enumerated()), id: \.element.id) { i, m in
                            row(m, last: i == model.history.count - 1).id(m.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: model.history) { _, h in
                    if let last = h.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            if let t = model.live[side], !t.isEmpty {
                Text(t).foregroundStyle(.yellow).font(.body)
            }
            HStack(spacing: 10) {
                Button { focused = false; model.tapMic(side) } label: {
                    Image(systemName: model.active == side ? "stop.fill" : "mic.fill")
                        .font(.title2)
                        .frame(width: 60, height: 60)
                        .background(model.active == side ? Color.red : Color.gray.opacity(0.6))
                        .clipShape(Circle())
                }
                .foregroundStyle(.white)
                if model.active == side {
                    Button(side == .jp ? "✕ やめる" : "✕ 取消") { model.cancel(side) }
                        .buttonStyle(.bordered)
                }
                TextField(side.placeholder, text: $input)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                Button(side.send, action: send).buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(editField == "src" ? (side == .jp ? "聞き取りを修正" : "改返講咗乜") : (side == .jp ? "翻訳を修正" : "改翻譯"),
               isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("", text: $editText)
            Button(editField == "src" ? (side == .jp ? "再翻訳" : "重新翻譯") : (side == .jp ? "保存" : "儲存")) {
                if let m = editing {
                    if editField == "src" { model.retranslate(m.id, src: editText) } else { model.setOut(m.id, out: editText) }
                }
                editing = nil
            }
            Button(side == .jp ? "やめる" : "取消", role: .cancel) { editing = nil }
        }
    }

    private func send() {
        let v = input
        input = ""
        focused = false
        model.translate(side, v)
    }

    private func startEdit(_ m: Msg, _ field: String) {
        editField = field
        editText = field == "src" ? m.src : m.out
        editing = m
    }

    @ViewBuilder
    private func row(_ m: Msg, last: Bool) -> some View {
        let mine = m.from == side
        VStack(alignment: .leading, spacing: 4) {
            if mine {
                // what I said, with the translation small underneath
                Text(m.src).font(.title3.weight(.semibold))
                if !m.out.isEmpty {
                    if side == .hk {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("→").font(.subheadline).foregroundStyle(.secondary)
                            RubyText(text: m.out, rb: m.rb, size: 16, color: .secondaryLabel)
                        }
                    } else {
                        Text("→ " + m.out).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if m.done {
                    HStack(spacing: 14) {
                        Button(side.fix) { startEdit(m, "src") }
                    }.font(.footnote)
                }
                if m.done && !m.guess.isEmpty {
                    Text((side == .jp ? "⚠️ 聞き取りが不確か。たぶん：" : "⚠️ 可能聽錯，AI 估你講：") + m.guess)
                        .font(.footnote).foregroundStyle(.orange)
                }
                if side == .hk && !m.yue.isEmpty { Text("回譯：" + m.yue).font(.footnote).foregroundStyle(.secondary) }
                if side == .hk && !m.en.isEmpty { Text("EN: " + m.en).font(.footnote).foregroundStyle(.secondary) }
            } else {
                // the other person's words, translated big
                Text(m.out.isEmpty ? "…" : m.out)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(m.done ? .primary : .secondary)
                if side == .hk { RubyText(text: m.src, rb: m.rb, size: 16, color: .secondaryLabel) }
                else { Text(m.src).font(.subheadline).foregroundStyle(.secondary) }
                if m.done && !m.out.isEmpty {
                    HStack(spacing: 14) {
                        Button(side.play) { model.speaker.speak(m.out, side: side) }
                        Button(side.fix) { startEdit(m, "out") }
                    }.font(.footnote)
                }
                if m.done && !m.guess.isEmpty {
                    Text(side == .jp ? "⚠️ 音声認識が不確かです" : "⚠️ 對方講嘅可能聽錯：" + m.guess)
                        .font(.footnote).foregroundStyle(.orange)
                }
            }
        }
        .opacity(!mine && !last ? 0.6 : 1)
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    @AppStorage(K.key) private var apiKey = ""
    @AppStorage(K.model) private var modelId = "claude-opus-5-5"
    @AppStorage(K.effort) private var effort = "medium"
    @AppStorage(K.silence) private var silence = 3.0
    @AppStorage(K.extras) private var extras = true
    @AppStorage(K.custom) private var custom = ""
    @AppStorage(K.note) private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-...", text: $apiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Anthropic API key") } footer: { Text("只會存喺呢部手機，直接傳去 Anthropic。") }
                Section("翻譯") {
                    Picker("翻譯模型", selection: $modelId) {
                        Text("Claude Opus 5.5（最準）").tag("claude-opus-5-5")
                        Text("Claude Sonnet 5.5").tag("claude-sonnet-5-5")
                        Text("Claude Haiku 5.5（最快最平）").tag("claude-haiku-5-5")
                    }
                    Picker("思考程度", selection: $effort) {
                        Text("準確優先").tag("medium")
                        Text("速度優先").tag("low")
                    }
                    Toggle("廣東話嗰邊：日文加五十音，我講嘅句加回譯同英文對照", isOn: $extras)
                }
                Section("講嘢") {
                    Picker("停頓幾耐先翻譯", selection: $silence) {
                        Text("1.5 秒").tag(1.5)
                        Text("3 秒").tag(3.0)
                        Text("5 秒").tag(5.0)
                        Text("唔自動，自己撳停").tag(0.0)
                    }
                    HStack {
                        Button("🔊 試日文") { model.speaker.speak("こんにちは。翻訳アプリのテストです。", side: .jp) }
                        Spacer()
                        Button("🔊 試廣東話") { model.speaker.speak("你好，呢個係翻譯App嘅試聲。", side: .hk) }
                    }.buttonStyle(.borderless)
                    Text("日文聲音：\(model.speaker.voice(for: .jp)?.name ?? "搵唔到")　粵語聲音：\(model.speaker.voice(for: .hk)?.name ?? "搵唔到")")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    TextField("例如：二手車買賣", text: $custom)
                } header: { Text("自己輸入主題") } footer: { Text("主題揀「✏️ 自己輸入」先會用。") }
                Section {
                    TextEditor(text: $note).frame(minHeight: 90)
                } header: { Text("補充資料（可以唔填）") } footer: { Text("品牌、產品名、店名、人名等，每次翻譯都會參考。") }
                Section { Text("iOS 版 1.0 (2)").foregroundStyle(.secondary) }
            }
            .navigationTitle("設定")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
