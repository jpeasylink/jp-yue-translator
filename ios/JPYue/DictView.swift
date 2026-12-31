import SwiftUI

// MARK: 字典 page (build 70), opened from 主頁

struct DictView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var q = ProcessInfo.processInfo.environment["DICT_QUERY"] ?? ""
    @State private var found = DictResult()
    @State private var searched = ""
    @State private var focused = false
    @State private var path = NavigationPath()
    @Environment(\.pad) private var pad
    /// the word in the right column (iPad on its side)
    @State private var sel: DictEntry?
    @State private var saved: [DictEntry] = []
    @StateObject private var cm = CourseModel()
    /// PHOTO_TEST: a picture file, for the simulator
    @State private var photo = ProcessInfo.processInfo.environment["PHOTO_TEST"].flatMap(UIImage.init(contentsOfFile:)).map { ReadPhoto($0) }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                // build 81: an iPad on its side shows the word beside the list
                if pad == .wide {
                    PadColumns(width: 400) { list } right: {
                        if let e = sel { DictEntryView(entry: e, inColumn: true) { sel = $0 }.id(e.id) }
                        else { PadEmpty(icon: "character.book.closed.ja", text: L("揀左邊嘅詞，呢度會顯示解釋、讀音同例句。")) }
                    }
                } else { list }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(L("字典"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { model.speaker.stop(); dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: "about") { Image(systemName: "info.circle") }.accessibilityLabel(L("字典資料來源"))
                }
            }
            .navigationDestination(for: DictEntry.self) { DictEntryView(entry: $0) }
            .navigationDestination(item: $photo) { PhotoReadView(photo: $0) }
            .navigationDestination(for: String.self) { s in
                if s == "review" { ReviewView(cm: cm) } else { DictAboutView() }
            }
        }
        .task(id: q) {
            // a short wait, so fast typing doesn't look up every letter
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let r = await DictDB.shared.search(q)
            guard !Task.isCancelled else { return }
            found = r
            searched = q
            // the best match is shown at once beside the list
            if !q.isEmpty { sel = r.words.first ?? r.meanings.first }
        }
        .task(id: cm.cards.count) { saved = await DictDB.shared.entries(DictSaved.ids(cm.cards)) }
        // with saved words the page opens on them, not on the keyboard
        .onAppear { if q.isEmpty, DictSaved.ids(cm.cards).isEmpty { focused = true } }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if q.isEmpty { hints; savedList }
                else if found.isEmpty && searched == q {
                    Text(L("搵唔到「\(q)」。字典只可以查單字，整句請用「翻譯」。")).font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 20)
                }
                if !q.isEmpty {
                    section(L("日文詞"), found.words)
                    section(L("按意思搵"), found.meanings)
                }
            }
            .padding(16)
            .readable()
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.bg.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) { box }
    }

    private var box: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            LangField(text: $q, lang: Me.lang, placeholder: L("日文、讀音、中文或者英文"), focused: $focused, returnKey: .search) { focused = false }
                .frame(height: 40)
            if !q.isEmpty {
                Button { q = ""; focused = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .accessibilityLabel(L("清除"))
            }
            PhotoButton(photo: $photo, speaker: model.speaker)
        }
        .padding(.leading, 12).padding(.trailing, 4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .readable()
        .background(Theme.bg)
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("查字唔使上網，亦唔使用 AI。"))
            Text(L("可以打漢字、假名、羅馬字（taberu），或者用中文、英文意思搵日文。變咗形嘅動詞同形容詞（食べました）都查到。"))
            Text(L("喺翻譯、日文傾偈、日文課程入面，撳日文句子嘅任何一個詞都可以即刻查。"))
            Text(L("撳相機掣可以影相或者揀相，認出入面嘅日文字再查。認字喺手機入面做，相唔會傳出去。"))
        }
        .font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 8)
    }

    @ViewBuilder private var savedList: some View {
        if !cm.cards.isEmpty {
            NavigationLink(value: "review") {
                HStack {
                    Label(L("溫習"), systemImage: "rectangle.stack").font(.headline)
                    Spacer()
                    let n = cm.dueCards.count
                    Text(n == 0 ? L("今日已完成溫習（共 \(cm.cards.count) 張卡）") : L("今日要溫 \(n) 張"))
                        .font(.subheadline).foregroundStyle(n > 0 ? Theme.warn : Theme.muted)
                }
                .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
            }
            .padding(.top, 8)
        }
        section(L("已收藏嘅生字"), saved)
    }

    @ViewBuilder private func section(_ title: String, _ es: [DictEntry]) -> some View {
        if !es.isEmpty {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).padding(.top, 6)
            ForEach(es) { e in
                if pad == .wide {
                    Button { focused = false; model.speaker.stop(); sel = e } label: { DictRow(e: e, on: sel?.id == e.id) }.buttonStyle(.plain)
                } else { NavigationLink(value: e) { DictRow(e: e) }.buttonStyle(.plain) }
            }
        }
    }
}

struct DictRow: View {
    let e: DictEntry
    var on = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(e.title).font(Font(RubyText.jaFont(20 * Pad.k))).foregroundStyle(.white)
                if e.title != e.reading { Text(e.reading).font(Font(RubyText.jaFont(14 * Pad.k))).foregroundStyle(Theme.muted) }
                Spacer(minLength: 0)
                if e.common { DictTag(t: L("常用")) }
            }
            Text(e.senses.prefix(3).map(\.text).joined(separator: "；")).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay { if on { RoundedRectangle(cornerRadius: 12).stroke(Theme.accent(.jp), lineWidth: 2) } }
        .contentShape(Rectangle())
    }
}

struct DictTag: View {
    let t: String
    var body: some View {
        Text(t).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.white.opacity(0.1), in: Capsule()).foregroundStyle(Theme.muted)
    }
}

struct DictEntryView: View {
    @EnvironmentObject var model: AppModel
    let entry: DictEntry
    /// other words it could be, when it was tapped in a sentence
    var others: [DictEntry] = []
    /// beside the list: the next word opens in the same place
    var inColumn = false
    var onPick: (DictEntry) -> Void = { _ in }
    @State private var card: SRSCard?
    @State private var askRemove = false
    @State private var examples: [DictExample] = []
    @State private var kanji: [DictKanji] = []
    @State private var pitch: [Pitch] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    if entry.kana { Text(entry.reading).font(Font(RubyText.jaFont(34 * Pad.k))) }
                    else { RubyText(text: entry.word, rb: [[entry.word, entry.reading]], size: 34, color: .white) }
                    let others = (entry.kana ? entry.words : Array(entry.words.dropFirst())) + entry.readings.dropFirst()
                    if !others.isEmpty {
                        Text(L("其他寫法／讀音：\(others.joined(separator: "、"))")).font(.footnote).foregroundStyle(Theme.muted)
                    }
                    HStack(spacing: 8) {
                        // the kana, so a word with several readings is read the way it is shown
                        CourseChip(t: L("播放"), icon: "play.fill") { model.speaker.speak(entry.reading, side: .jp, lang: .ja) }
                        CourseChip(t: L("複製"), icon: "doc.on.doc") { UIPasteboard.general.string = entry.title }
                        CourseChip(t: card == nil ? L("收藏") : L("已收藏"), icon: card == nil ? "star" : "star.fill", on: card != nil) {
                            if let c = card, c.reps > 0 { askRemove = true } else { card = DictSaved.toggle(entry) }
                        }
                    }
                    if entry.common { DictTag(t: L("常用")) }
                    if !pitch.isEmpty {
                        Flow(spacing: 14) { ForEach(pitch, id: \.self) { PitchView(p: $0) } }.padding(.top, 4)
                    }
                }
                ForEach(Array(entry.senses.enumerated()), id: \.offset) { n, s in sense(n + 1, s) }
                    .textSelection(.enabled)   // only here: selectable text takes the taps of what is around it
                if Me.lang != .en, entry.senses.contains(where: { $0.zh == nil }) {
                    Text(L("未有中文解釋嘅意思會顯示英文。")).font(.footnote).foregroundStyle(Theme.muted)
                }
                if let c = Conjugate.table(entry) { ConjugationView(table: c) }
                if !examples.isEmpty {
                    Text(L("例句")).font(.headline).padding(.top, 6)
                    ForEach(examples) { example($0) }
                }
                if !kanji.isEmpty {
                    Text(L("漢字")).font(.headline).padding(.top, 6)
                    ForEach(kanji) { KanjiCard(k: $0) }
                }
                if !others.isEmpty {
                    Text(L("亦可能係")).font(.headline).padding(.top, 6)
                    ForEach(others) { e in
                        if inColumn { Button { onPick(e) } label: { DictRow(e: e) }.buttonStyle(.plain) }
                        else { NavigationLink(value: e) { DictRow(e: e) }.buttonStyle(.plain) }
                    }
                }
            }
            .padding(16)
            .readable()
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { card = DictSaved.card(entry) }
        .task {
            pitch = await DictDB.shared.pitch(entry)
            examples = await DictDB.shared.examples(entry.id)
            kanji = await DictDB.shared.kanji(in: entry.title)
        }
        .onDisappear { model.speaker.stop() }
        .confirmationDialog(L("取消收藏？呢個詞嘅溫習進度會一齊刪除。"), isPresented: $askRemove, titleVisibility: .visible) {
            Button(L("取消收藏"), role: .destructive) { card = DictSaved.toggle(entry) }
        }
    }

    private func example(_ x: DictExample) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let p = Furigana.parse(x.ja)
            JaText(text: p.text, rb: p.pairs, size: 18)
            Text(x.meaning + (x.showsAI ? L("（AI 譯）") : "")).font(.subheadline).foregroundStyle(Theme.muted)
            HStack {
                CourseChip(t: L("播放"), icon: "play.fill") { model.speaker.speak(p.text, side: .jp, lang: .ja) }
                CourseChip(t: L("慢速播放"), icon: "tortoise") { model.speaker.speak(p.text, side: .jp, lang: .ja, slow: true) }
                Spacer()
                // the licence asks for the source and author
                Link("Tatoeba #\(String(x.id))" + (x.by.isEmpty ? "" : " " + x.by), destination: URL(string: "https://tatoeba.org/sentences/show/\(x.id)")!)
                    .font(.caption2).foregroundStyle(Theme.faint).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func sense(_ n: Int, _ s: DictSense) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let labels = DictLabel.names(s.pos + s.tags)
            if !labels.isEmpty { Text(labels.joined(separator: "・")).font(.caption).foregroundStyle(Theme.accent(.jp)) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if entry.senses.count > 1 { Text("\(n).").foregroundStyle(Theme.muted) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.text).foregroundStyle(.white)
                    // the original stays in sight: the Chinese is a machine translation of it
                    if s.zh != nil { Text(s.en).font(.footnote).foregroundStyle(Theme.muted) }
                    if !s.only.isEmpty { Text(L("只限：\(s.only)")).font(.footnote).foregroundStyle(Theme.muted) }
                    if !s.info.isEmpty { Text(s.info).font(.footnote).foregroundStyle(Theme.muted) }
                }
            }
        }
    }
}

/// where the dictionary comes from (its licence asks for this page)
struct DictAboutView: View {
    @State private var date = ""
    @State private var words = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("JMdict").font(.title2.weight(.bold))
                Text("This app uses the JMdict/EDICT dictionary files. These files are the property of the Electronic Dictionary Research and Development Group, and are used in conformance with the Group's licence.")
                if !date.isEmpty { Text(L("資料日期：\(date)，共 \(words) 個詞。新資料會跟 App 更新。")) }
                Text(L("中文解釋唔係 JMdict 原有，係預先用 AI 由英文翻譯，可能有錯；每個意思下面都有英文原文可以對照。"))
                Text(L("字典資料同中文解釋都以 CC BY-SA 4.0 授權公開，任何人都可以按同一授權使用。"))
                Link(L("JMdict 網頁"), destination: URL(string: "https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project")!)
                Link(L("EDRDG 授權條款"), destination: URL(string: "https://www.edrdg.org/edrdg/license.html")!)
                Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                Link(L("中文解釋資料"), destination: URL(string: "https://github.com/jpeasylink/jp-yue-translator")!)
                Text("Tatoeba").font(.title2.weight(.bold)).padding(.top, 10)
                Text(L("例句同翻譯來自 Tatoeba 網站嘅義工，以 CC BY 2.0 FR 授權；每句都有編號同作者，撳入去可以睇原文。部分中文翻譯由簡體轉做繁體。標明「AI 譯」嘅中文係我哋預先用 AI 翻譯，可能有錯。"))
                Link(L("Tatoeba 網頁"), destination: URL(string: "https://tatoeba.org")!)
                Link("CC BY 2.0 FR", destination: URL(string: "https://creativecommons.org/licenses/by/2.0/fr/")!)
                Text("KANJIDIC2").font(.title2.weight(.bold)).padding(.top, 10)
                Text(L("漢字嘅音讀、訓讀同年級來自 KANJIDIC2，同 JMdict 一樣屬於 EDRDG，以 CC BY-SA 4.0 授權。"))
                Link(L("KANJIDIC 網頁"), destination: URL(string: "https://www.edrdg.org/wiki/index.php/KANJIDIC_Project")!)
                Text("KanjiVG").font(.title2.weight(.bold)).padding(.top, 10)
                Text(L("筆順圖來自 KanjiVG，© Ulrich Apel，以 CC BY-SA 3.0 授權；呢度加咗動畫。"))
                Link(L("KanjiVG 網頁"), destination: URL(string: "https://kanjivg.tagaini.net")!)
                Link("CC BY-SA 3.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/3.0/")!)
                Text("Kanjium").font(.title2.weight(.bold)).padding(.top, 10)
                Text("The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database.")
                Text(L("音調係東京口音，以 CC BY-SA 4.0 授權。"))
                Link(L("Kanjium 網頁"), destination: URL(string: "https://github.com/mifunetoshiro/kanjium")!)
            }
            .font(.subheadline)
            .padding(16)
            .readable()
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(L("字典資料來源"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            date = await DictDB.shared.info("date")
            words = await DictDB.shared.info("words")
        }
    }
}

/// JMdict's codes in the user's language; codes not listed are left out
enum DictLabel {
    static func names(_ codes: [String]) -> [String] {
        var out: [String] = []
        for c in codes { if let n = name(c), !out.contains(n) { out.append(n) } }
        return out
    }
    private static func name(_ c: String) -> String? {
        if c.hasPrefix("v5") || c == "v4r" { return L("五段動詞（I 類）") }
        if c.hasPrefix("v1") { return L("一段動詞（II 類）") }
        if c.hasPrefix("vs-") || c == "vk" { return L("不規則動詞（III 類）") }
        switch c {
        case "n", "n-pr": return L("名詞")
        case "vs": return L("可加する")
        case "vt": return L("他動詞")
        case "vi": return L("自動詞")
        case "adj-i", "adj-ix": return L("い形容詞")
        case "adj-na": return L("な形容詞")
        case "adj-no": return L("可加の")
        case "adj-pn": return L("連體詞")
        case "adj-t", "adv-to": return L("たる／と")
        case "adv": return L("副詞")
        case "aux", "aux-v", "aux-adj": return L("助動詞")
        case "conj": return L("接續詞")
        case "ctr": return L("量詞")
        case "exp": return L("慣用表達")
        case "int": return L("感歎詞")
        case "num": return L("數詞")
        case "pn": return L("代名詞")
        case "pref", "n-pref": return L("接頭詞")
        case "suf", "n-suf": return L("接尾詞")
        case "prt": return L("助詞")
        case "uk": return L("通常寫假名")
        case "col": return L("口語")
        case "sl", "net-sl": return L("俚語")
        case "hon": return L("尊敬語")
        case "hum": return L("謙讓語")
        case "pol": return L("禮貌語")
        case "fam": return L("親密用語")
        case "arch", "obs": return L("古語")
        case "dated": return L("舊式講法")
        case "rare": return L("少用")
        case "form": return L("書面語")
        case "derog": return L("貶義")
        case "vulg", "X": return L("粗俗")
        case "abbr": return L("簡稱")
        case "id": return L("慣用語")
        case "on-mim": return L("擬聲擬態語")
        case "yoji": return L("四字熟語")
        case "proverb": return L("諺語")
        case "chn": return L("兒語")
        case "male": return L("男性用語")
        case "fem": return L("女性用語")
        default: return nil
        }
    }
}

// MARK: saved words (build 71): review cards in the course's 溫習, id "d:<entry>"

@MainActor
enum DictSaved {
    static let changed = Notification.Name("dictSavedChanged")
    /// newest first
    static func ids(_ cards: [SRSCard]) -> [Int] { cards.reversed().compactMap { $0.id.hasPrefix("d:") ? Int($0.id.dropFirst(2)) : nil } }
    static func card(_ e: DictEntry) -> SRSCard? { read().first { $0.id == "d:\(e.id)" } }
    private static func read() -> [SRSCard] { CourseStore.read("srs.json", [SRSCard].self) ?? [] }

    /// save the word, or take it out again; returns its card when it is saved
    static func toggle(_ e: DictEntry) -> SRSCard? {
        var cards = read()
        var new: SRSCard?
        if let i = cards.firstIndex(where: { $0.id == "d:\(e.id)" }) { cards.remove(at: i) }
        else {
            let front = e.kana ? e.reading : Furigana.split(e.word, e.reading).map { $0.0 + ($0.1.map { "[\($0)]" } ?? "") }.joined()
            new = SRSCard(id: "d:\(e.id)", lesson: "", front: front, back: e.senses.prefix(3).map(\.text).joined(separator: "\n"))
            cards.append(new!)
        }
        CourseStore.write(cards, "srs.json")
        NotificationCenter.default.post(name: changed, object: nil)
        return new
    }
}

// MARK: 變化表

struct ConjugationView: View {
    let table: Conjugation
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text(L("普通形")).frame(maxWidth: .infinity, alignment: .leading); Text(L("禮貌形")).frame(maxWidth: .infinity, alignment: .leading) }
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                ForEach(table.rows) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Lv(r.id)).font(.caption).foregroundStyle(Theme.accent(.jp))
                        HStack(alignment: .bottom, spacing: 8) { cell(r.plain); cell(r.polite) }
                    }
                }
                if let h = table.honorific { honor(L("尊敬語（講對方）"), h) }
                if let h = table.humble { honor(L("謙讓語（講自己）"), h) }
            }
            .padding(.top, 8)
        } label: { Text(L("變化表")).font(.headline).foregroundStyle(.white) }
        .tint(Theme.muted)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }
    @ViewBuilder private func cell(_ f: Conjugation.Form?) -> some View {
        if let f { RubyText(text: f.text, rb: [[f.text, f.kana]], size: 17, color: .white).frame(maxWidth: .infinity, alignment: .leading) }
        else { Text("—").foregroundStyle(Theme.faint).frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func honor(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption).foregroundStyle(Theme.accent(.jp))
            RubyText(text: s, rb: nil, size: 17, color: .white)
        }
    }
}

// MARK: Japanese text where a tap on a word looks it up

struct JaText: View {
    let text: String
    let rb: [[String]]?
    var size: CGFloat = 16
    var color: UIColor = .white
    @State private var hit: Hit?

    struct Hit: Identifiable {
        let id = UUID()
        let surface: String, entries: [DictEntry]
    }

    var body: some View {
        RubyText(text: text, rb: rb, size: size, color: color, onTap: { at in
            Task { if let w = await DictDB.shared.word(in: text, at: at, rb: rb) { hit = Hit(surface: w.surface, entries: w.entries) } }
        })
        .accessibilityHint(L("撳一個詞可以查字典"))
        .wordSheet($hit)
    }
}

extension View {
    /// the word looked up, over the page
    func wordSheet(_ hit: Binding<JaText.Hit?>) -> some View {
        sheet(item: hit) { h in
            NavigationStack {
                Group {
                    if let e = h.entries.first { DictEntryView(entry: e, others: Array(h.entries.dropFirst().prefix(6))) }
                    else {
                        Text(L("字典冇「\(h.surface)」呢個詞，可能係人名、地名或者新詞。")).foregroundStyle(Theme.muted).padding(24)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
                    }
                }
                .navigationTitle(h.surface)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { hit.wrappedValue = nil } } }
                .navigationDestination(for: DictEntry.self) { DictEntryView(entry: $0) }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
    }
}
