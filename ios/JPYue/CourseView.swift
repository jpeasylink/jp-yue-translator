import SwiftUI

// MARK: 📚 日文課程 page (build 35)

struct CourseView: View {
    @EnvironmentObject var model: AppModel
    var onBack: () -> Void = {}
    @StateObject private var cm = CourseModel()
    @State private var level = ""
    @State private var path: [CourseRoute] = []
    @Environment(\.pad) private var pad

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                // build 81: an iPad on its side has the levels and topics on the left, the lessons on the right
                if pad == .wide {
                    PadColumns {
                        ScrollView { VStack(alignment: .leading, spacing: 14) { top; levelPicker }.padding(16) }
                    } right: {
                        ScrollView { VStack(alignment: .leading, spacing: 14) { lessons }.padding(16).readable() }.id(shown)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            top
                            levelPicker
                            lessons
                        }
                        .padding(16)
                        .readable()
                    }
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("‹ 主頁")) { model.speaker.stop(); onBack() } }
                ToolbarItem(placement: .principal) { Text(L("日文課程")).font(.headline) }
            }
            .navigationDestination(for: CourseRoute.self) { r in
                switch r {
                case .lesson(let id): if let l = Syllabus.lesson(id) { LessonView(lesson: l, cm: cm, path: $path).id(id) }
                case .review: ReviewView(cm: cm)
                case .test(let lv): LevelTestView(level: lv, cm: cm)
                case .about: CourseAbout()
                }
            }
        }
        .onAppear { if level.isEmpty { level = cm.progress.start } }
    }

    @ViewBuilder private var lessons: some View {
        levelHeader
        ForEach(Syllabus.lessons[shown] ?? []) { l in lessonRow(l) }
        NavigationLink(value: CourseRoute.about) {
            Label(L("關於呢個課程／資料來源"), systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.muted)
        }
        .padding(.top, 6)
    }

    private var shown: String { level.isEmpty ? cm.progress.start : level }

    private var top: some View {
        VStack(spacing: 10) {
            // build 45: the lessons are explained in Cantonese; 國語 / English versions come later
            // build 46: per level, the 國語 version replaces the note once that level is translated
            if Me.lang == .en || (Me.lang == .zh && !CourseZh.levelDone(shown)) {
                Text(Me.lang == .en
                     ? "The English-explained version of this course is coming. For now, meanings and explanations are in Cantonese (Traditional Chinese)."
                     : Strs.script("國語版 \(shown) 課程製作中。這一級的生字意思、文法解釋和練習暫時使用廣東話（繁體）。"))
                    .font(.footnote).foregroundStyle(Theme.warn)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            }
            if let l = cm.continueLesson {
                NavigationLink(value: CourseRoute.lesson(l.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cm.progress.last == nil ? L("開始學習") : L("繼續上次進度")).font(.headline)
                            Text(L("\(Syllabus.name(l.level)) 第\(l.n)課　\(l.title)")).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding(14)
                    .background(Theme.accent(.jp), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
                }
            }
            NavigationLink(value: CourseRoute.review) {
                HStack {
                    Text(L("溫習")).font(.headline)
                    Spacer()
                    let n = cm.dueCards.count
                    Text(cm.cards.isEmpty ? L("學完一課就有得溫") : n == 0 ? L("今日已完成溫習（共 \(cm.cards.count) 張卡）") : L("今日要溫 \(n) 張"))
                        .font(.subheadline).foregroundStyle(n > 0 ? Theme.warn : Theme.muted)
                    Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.white)
            }
        }
    }

    private var levelPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 6) {
            ForEach(Syllabus.levels, id: \.self) { lv in
                Button { level = lv } label: {
                    VStack(spacing: 4) {
                        Text(lv).font(.subheadline.weight(.bold))
                        ProgressView(value: cm.levelDone(lv)).tint(.green).frame(height: 3)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(lv == shown ? Color.white.opacity(0.16) : Theme.card, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
                }
            }
        }
        // 進階專題 (build 53): topic packs after N1
        Text(L("進階專題")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).padding(.top, 2)
        ForEach(Syllabus.packs, id: \.self) { pk in
            Button { level = pk } label: {
                HStack(spacing: 10) {
                    Image(systemName: Syllabus.packIcon[pk] ?? "book").frame(width: 22)
                    Text(Syllabus.name(pk)).font(.subheadline.weight(.bold))
                    Spacer()
                    ProgressView(value: cm.levelDone(pk)).tint(.green).frame(width: 60)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(pk == shown ? Color.white.opacity(0.16) : Theme.card, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
            }
        }
        }
    }

    private var levelHeader: some View {
        let ls = Syllabus.lessons[shown] ?? []
        let done = ls.filter { cm.progress.done[$0.id] != nil }.count
        return VStack(alignment: .leading, spacing: 8) {
            Text(Syllabus.levelNote[shown] ?? "").font(.subheadline).foregroundStyle(Theme.muted)
            if Syllabus.isPack(shown) { Text(Syllabus.name(shown)).font(.title3.weight(.bold)) }
            Text(L("完成 \(done)／\(ls.count) 課") + (cm.progress.tests[shown].map { L("　等級測驗最高 \($0)%") } ?? ""))
                .font(.footnote).foregroundStyle(Theme.muted)
            if !Syllabus.isPack(shown) { HStack(spacing: 8) {
                if cm.progress.start != shown {
                    Button(L("由 \(shown) 開始學")) { cm.progress.start = shown; cm.progress.last = nil; cm.saveProgress() }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.card, in: Capsule())
                } else {
                    Text(L("由呢級開始")).font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer()
                NavigationLink(value: CourseRoute.test(shown)) {
                    Text(L("\(shown) 等級測驗")).font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.card, in: Capsule())
                }
            }
            .foregroundStyle(.white) }
        }
    }

    private func lessonRow(_ l: CourseLesson) -> some View {
        NavigationLink(value: CourseRoute.lesson(l.id)) {
            HStack(alignment: .top, spacing: 10) {
                Text("\(l.n)").font(.headline).frame(width: 28, height: 28)
                    .background(cm.progress.done[l.id] != nil ? Color.green.opacity(0.35) : Color.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(l.title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    Text(l.grammar.joined(separator: "　")).font(.footnote).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if let s = cm.progress.done[l.id] { Text("\(s)%").font(.footnote).foregroundStyle(.green) }
                else if cm.progress.last == l.id { Text(L("學緊")).font(.footnote).foregroundStyle(Theme.warn) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.white)
        }
    }
}

enum CourseRoute: Hashable {
    case lesson(String), review, test(String), about
}

// MARK: shared bits

struct JaCard: View {
    @EnvironmentObject var model: AppModel
    let ja: String          // with readings
    var yue: String = ""
    var size: CGFloat = 19
    var shadow: Bool = true
    @StateObject private var mic = PrepMic()
    @State private var said: ShadowOutcome?

    var body: some View {
        let p = Furigana.parse(ja)
        VStack(alignment: .leading, spacing: 6) {
            JaText(text: p.text, rb: p.pairs, size: size)
            if !yue.isEmpty { Text(yue).font(.subheadline).foregroundStyle(Theme.muted) }
            Flow(spacing: 6) {
                CourseChip(t: L("播放"), icon: "play.fill") { model.speaker.speak(p.text, side: .jp, lang: .ja) }
                CourseChip(t: L("慢速播放"), icon: "tortoise") { model.speaker.speak(p.text, side: .jp, lang: .ja, slow: true) }
                if shadow {
                    CourseChip(t: Shadow.button(mic.on == "s", again: said != nil), icon: Shadow.icon(mic.on == "s"), on: mic.on == "s") {
                        said = nil
                        mic.toggle("s", locale: "ja-JP", raw: true, shadow: true, model: model) { s in
                            said = ShadowOutcome(text: L("評分中…"))
                            let wav = mic.lastWav
                            Task { said = await Shadow.assess(said: s, wav: wav, ja: p.text, readings: p.pairs) }
                        }
                    }
                    if mic.on == "s" {
                        CourseChip(t: L("取消"), icon: "xmark") { mic.cancel(model) }
                        CourseChip(t: L("重錄"), icon: "arrow.counterclockwise") { mic.redo(model) }
                    }
                }
            }
            if mic.on == "s" { Text(Shadow.status(mic)).font(.footnote).foregroundStyle(.yellow) }
            else if let o = said { ShadowResultView(o: o, ja: p.text, readings: p.pairs, size: size) }
            else if !mic.err.isEmpty { Text(mic.err).font(.footnote).foregroundStyle(Theme.warn) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear { mic.cancel(model) }
    }
}

struct CourseChip: View {
    let t: String
    var icon: String? = nil
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.caption) }
                Text(t)
            }
            .font(.footnote).padding(.horizontal, 10).frame(height: 32)
                .background(on ? Color.yellow.opacity(0.85) : Color.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.25)))
                .foregroundStyle(on ? .black : .white)
        }
        .buttonStyle(.plain)
    }
}

// MARK: one lesson

struct LessonView: View {
    @EnvironmentObject var model: AppModel
    let lesson: CourseLesson
    @ObservedObject var cm: CourseModel
    @Binding var path: [CourseRoute]
    @State private var tab = 0
    @State private var showExtra = false
    @State private var practiceExtra = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("\(Syllabus.name(lesson.level)) 第\(lesson.n)課　\(lesson.title)")).font(.title3.weight(.bold))
                Text(L("主題：\(lesson.theme)　文法：\("\u{1}")").replacingOccurrences(of: "\u{1}", with: lesson.grammar.joined(separator: "、"))).font(.footnote).foregroundStyle(Theme.muted)
                if let c = cm.content(lesson.id) {
                    Picker("", selection: $tab) {
                        Text(L("生字")).tag(0); Text(L("文法")).tag(1); Text(L("例句")).tag(2); Text(L("練習")).tag(3)
                    }
                    .pickerStyle(.segmented)
                    switch tab {
                    case 0: vocab(c)
                    case 1: grammar(c)
                    case 2: examples(c)
                    default:
                        if !c.extraQuiz.isEmpty {
                            Picker("", selection: $practiceExtra) {
                                Text(L("課文練習")).tag(false); Text(L("延伸生字練習")).tag(true)
                            }
                            .pickerStyle(.segmented)
                        }
                        if practiceExtra && !c.extraQuiz.isEmpty {
                            PracticeView(cm: cm, scope: lesson.id + "+x", bank: c.extraQuiz, size: 10) { _ in cm.learntExtra(lesson) } next: { EmptyView() }
                                .id("x")
                        } else {
                            PracticeView(cm: cm, scope: lesson.id, bank: c.quiz, size: 10) { s in cm.finishQuiz(lesson.id, score: s); cm.learnt(lesson) } next: { nextButton }
                                .id("q")
                        }
                    }
                } else {
                    notYet
                }
                if !cm.msg.isEmpty { Text(cm.msg).font(.footnote).foregroundStyle(Theme.warn) }
            }
            .padding(16)
            .readable(960)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { cm.open(lesson); cm.msg = "" }
        .onDisappear { model.speaker.stop() }
        .onChange(of: tab) { _, _ in model.speaker.stop() }
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.environment["COURSE_STUB"] == "1", cm.content(lesson.id) == nil { Task { await cm.generate(lesson) } }
            #endif
        }
    }

    private var notYet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("第一次開呢課，AI 老師會寫好生字、文法解釋、例句同練習，之後一直存喺部機，冇網都睇得。大約要 30 秒至 1 分鐘。"))
                .font(.subheadline).foregroundStyle(Theme.muted)
            if cm.busy == lesson.id {
                HStack(spacing: 8) { ProgressView(); Text(L("老師寫緊呢課…")).foregroundStyle(Theme.muted) }
            } else {
                Button { Task { await cm.generate(lesson) } } label: {
                    Text(L("開始呢課")).font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                        .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
                }
                .disabled(cm.busy != nil)
            }
        }
    }

    private func vocab(_ c: LessonContent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("\(c.vocab.count) 個生字。撳「播放生字」聽讀音，撳「跟讀練習」練發音。")).font(.footnote).foregroundStyle(Theme.muted)
            CardList { ForEach(c.vocab) { w in wordCard(w) } }
            if !c.extra.isEmpty {
                Button { withAnimation { showExtra.toggle() } } label: {
                    HStack {
                        Text(L("延伸生字（\(c.extra.count) 個）")).font(.headline)
                        Spacer()
                        Image(systemName: showExtra ? "chevron.up" : "chevron.down")
                    }
                    .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }
                if showExtra {
                    Text(L("同呢課主題有關、達到呢級程度要識嘅字。學完喺「練習」揀「延伸生字練習」，做完會加入溫習卡。"))
                        .font(.footnote).foregroundStyle(Theme.muted)
                    CardList { ForEach(c.extra) { w in wordCard(w) } }
                }
            }
            if cm.busy == lesson.id + "+" {
                HStack(spacing: 8) { ProgressView(); Text(L("加緊生字…")).foregroundStyle(Theme.muted) }
            } else {
                Button(L("＋ 多 15 個生字")) { Task { await cm.moreWords(lesson) } }
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 38)
                    .background(Theme.card, in: Capsule()).foregroundStyle(.white)
                    .disabled(cm.busy != nil)
            }
        }
    }

    private func wordCard(_ w: CourseWord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let p = Furigana.parse(w.w)
            JaText(text: p.text, rb: p.pairs, size: 26)
            HStack(spacing: 8) {
                Text(w.yue).font(.body.weight(.semibold))
                if !w.pos.isEmpty { Text(w.pos).font(.caption).foregroundStyle(Theme.muted) }
                Spacer()
                CourseChip(t: L("播放生字"), icon: "play.fill") { model.speaker.speak(p.text, side: .jp, lang: .ja) }
            }
            Divider().overlay(Color.white.opacity(0.1))
            if !w.ex.ja.isEmpty { JaCard(ja: w.ex.ja, yue: w.ex.yue, size: 17) }
            else { JaCard(ja: w.w, size: 17) }
        }
        // two beside each other (iPad): the same height
        .frame(maxWidth: Pad.on ? .infinity : nil, maxHeight: Pad.on ? .infinity : nil, alignment: .topLeading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func grammar(_ c: LessonContent) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(c.grammar) { g in
                VStack(alignment: .leading, spacing: 8) {
                    Text(CourseZh.label(g.p)).font(.title3.weight(.bold))
                    if !g.meaning.isEmpty { Text(g.meaning).font(.body.weight(.semibold)).foregroundStyle(Theme.accent(.jp)) }
                    if !g.form.isEmpty { MixedText(s: L("接續：\(g.form)"), size: 15, color: .white) }
                    if !g.yue.isEmpty { Text(g.yue).font(.subheadline).foregroundStyle(Theme.muted) }
                    if !g.mistake.isEmpty {
                        MixedText(s: L("常見錯誤：\(g.mistake)"), size: 13, color: UIColor(Theme.warn))
                    }
                    ForEach(Array(g.ex.enumerated()), id: \.offset) { _, e in
                        JaCard(ja: e.ja, yue: e.yue, size: 18).padding(.top, 4)
                    }
                }
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func examples(_ c: LessonContent) -> some View {
        let all = c.grammar.flatMap { g in g.ex.map { (g.p, $0) } } + c.vocab.compactMap { w in w.ex.ja.isEmpty ? nil : (w.id, w.ex) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("全課 \(all.count) 句例句，每句都可以播放、慢速播放同跟讀練習。")).font(.footnote).foregroundStyle(Theme.muted)
            CardList {
                ForEach(Array(all.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(x.0).font(.caption).foregroundStyle(Theme.faint)
                        JaCard(ja: x.1.ja, yue: x.1.yue, size: 18)
                    }
                    .frame(maxWidth: Pad.on ? .infinity : nil, maxHeight: Pad.on ? .infinity : nil, alignment: .topLeading)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    @ViewBuilder private var nextButton: some View {
        if let n = Syllabus.next(after: lesson.id) {
            Button {
                path.removeLast()
                path.append(.lesson(n.id))
            } label: {
                Text(L("下一課：\(Syllabus.name(n.level)) 第\(n.n)課 \(n.title) ›")).font(.headline).frame(maxWidth: .infinity).frame(height: 46)
                    .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
            }
        }
    }
}

// MARK: questions, one at a time

struct QuizView<Next: View>: View {
    @EnvironmentObject var model: AppModel
    let items: [QuizItem]
    var passage: String
    var onAnswer: (QuizItem, Bool) -> Void = { _, _ in }
    var onDone: (Int) -> Void
    @ViewBuilder var next: () -> Next
    @State private var i = 0
    @State private var picked: Int? = nil
    @State private var right = 0
    @State private var finished = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if items.isEmpty {
                Text(L("呢度未有題目。")).foregroundStyle(Theme.muted)
            } else if finished {
                let s = Int((Double(right) / Double(items.count) * 100).rounded())
                Text(L("完成！答啱 \(right)／\(items.count)（\(s)%）")).font(.title3.weight(.bold))
                Text(s >= 70 ? L("成績理想，可以進入下一課。") : L("建議溫習文法同生字之後再試。")).foregroundStyle(Theme.muted)
                next()
            } else {
                let q = items[i]
                Text(L("第 \(i + 1)／\(items.count) 題　") + kindName(q.kind)).font(.footnote).foregroundStyle(Theme.muted)
                if q.kind == "read", !passage.isEmpty {
                    JaCard(ja: passage, size: 17, shadow: false)
                        .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }
                if q.kind == "listen", let a = q.audio {
                    Button { play(a) } label: {
                        Label(L("再聽一次"), systemImage: "speaker.wave.2.fill").padding(.horizontal, 14).frame(height: 40)
                            .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
                    }
                }
                // a question on how a word is read shows no readings until it is answered
                let hide = q.rq && picked == nil
                let p = Furigana.parse(q.q)
                RubyText(text: p.text, rb: hide ? [] : p.pairs, size: 20, color: .white, onlyGiven: true)
                if q.kind == "order" {
                    OrderQuestion(q: q, answered: picked != nil) { ok in choose(ok ? q.answer : -1, q) }
                        .id(i)
                }
                ForEach(Array(q.choices.enumerated()), id: \.offset) { k, c in
                    Button { choose(k, q) } label: {
                        HStack {
                            MixedText(s: hide ? Furigana.parse(c).text : c, size: 17)
                            Spacer()
                            if picked != nil && k == q.answer { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                            else if picked == k { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
                        }
                        .padding(12)
                        .background(bg(k, q), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                    }
                    .disabled(picked != nil)
                }
                if let pk = picked {
                    // a listening question shows what was said once it is answered (build 38)
                    if q.kind == "listen", let a = q.audio {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("原句")).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                            JaCard(ja: a, yue: q.audioYue ?? "", size: 19, shadow: true)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if q.kind == "order" {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("正確句子")).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                            JaCard(ja: q.parts.joined(), yue: q.audioYue ?? "", size: 19, shadow: true)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    MixedText(s: (pk == q.answer ? L("正確。") : L("錯誤。")) + q.why, size: 15, color: pk == q.answer ? .systemGreen : UIColor(Theme.warn))
                    Button(i + 1 < items.count ? L("下一題 ›") : L("睇結果")) {
                        if i + 1 < items.count { i += 1; picked = nil; autoplay() } else {
                            finished = true
                            onDone(Int((Double(right) / Double(items.count) * 100).rounded()))
                        }
                    }
                    .font(.headline).padding(.horizontal, 18).frame(height: 42)
                    .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
                }
            }
        }
        .onAppear { autoplay() }
    }

    private func kindName(_ k: String) -> String {
        ["mc": L("揀答案"), "fill": L("填空"), "listen": L("聽力"), "read": L("閱讀"), "order": L("排句子")][k] ?? ""
    }
    private func play(_ a: String) { model.speaker.speak(Furigana.parse(a).text, side: .jp, lang: .ja) }
    private func autoplay() { if i < items.count, items[i].kind == "listen", let a = items[i].audio { play(a) } }
    private func choose(_ k: Int, _ q: QuizItem) {
        picked = k
        if k == q.answer { right += 1 }
        onAnswer(q, k == q.answer)
    }
    private func bg(_ k: Int, _ q: QuizItem) -> Color {
        guard let p = picked else { return Theme.card }
        if k == q.answer { return Color.green.opacity(0.25) }
        if k == p { return Color.red.opacity(0.25) }
        return Theme.card
    }
}

// MARK: review

struct ReviewView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var cm: CourseModel
    @State private var show = false
    @State private var doneToday = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = cm.dueCards.first {
                    Text(L("今日仲有 \(cm.dueCards.count) 張　已溫 \(doneToday) 張")).font(.footnote).foregroundStyle(Theme.muted)
                    VStack(alignment: .leading, spacing: 12) {
                        // build 76: a sentence I was stuck on in 日文朋友 is asked the other way round: how do I say this?
                        if c.id.hasPrefix("s:") { stuckCard(c) } else {
                        Text(c.id.hasPrefix("g:") ? L("文法") : L("生字")).font(.caption).foregroundStyle(Theme.faint)
                        let p = Furigana.parse(c.id.hasPrefix("g:") ? CourseZh.label(c.front) : c.front)
                        // a word is shown without its reading first: try to read it
                        RubyText(text: p.text, rb: show || c.id.hasPrefix("g:") ? p.pairs : [], size: 30, color: .white, onlyGiven: !show)
                        if show {
                            Text(cm.back(c)).font(.title3.weight(.semibold))
                            if !c.extra.isEmpty { JaCard(ja: c.extra, size: 17) }
                            if !c.id.hasPrefix("g:") { CourseChip(t: L("播放生字"), icon: "play.fill") { model.speaker.speak(p.text, side: .jp, lang: .ja) } }
                        }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    if show {
                        HStack(spacing: 8) {
                            gradeButton(L("唔記得"), 0, .red, c)
                            gradeButton(L("勉強記得"), 3, .orange, c)
                            gradeButton(L("容易"), 5, .green, c)
                        }
                    } else {
                        Button { show = true } label: {
                            Text(L("顯示答案")).font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                                .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
                        }
                    }
                } else {
                    Text(cm.cards.isEmpty ? L("未有卡。做完一課嘅練習，嗰課嘅生字同文法就會加入溫習。") : L("今日已完成溫習，聽日再嚟。"))
                        .foregroundStyle(Theme.muted)
                    if let n = cm.cards.map(\.due).min(), !cm.cards.isEmpty {
                        Text(L("下一張：\(n.formatted(date: .abbreviated, time: .shortened))")).font(.footnote).foregroundStyle(Theme.faint)
                    }
                }
            }
            .padding(16)
            .readable()
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(L("溫習"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func stuckCard(_ c: SRSCard) -> some View {
        Text(L("上次講唔出嘅句子，用日文點講？")).font(.caption).foregroundStyle(Theme.faint)
        Text(c.back).font(.title2)
        if show {
            JaCard(ja: c.front, size: 22)
            if !c.extra.isEmpty {
                Text(L("日本人會咁講")).font(.footnote).foregroundStyle(Theme.muted)
                JaCard(ja: c.extra, size: 19)
            }
        }
    }

    private func gradeButton(_ t: String, _ g: Int, _ color: Color, _ c: SRSCard) -> some View {
        Button { cm.grade(c.id, g); show = false; doneToday += 1 } label: {
            Text(t).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 46)
                .background(color.opacity(0.3), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
        }
    }
}

// MARK: end-of-level test

struct LevelTestView: View {
    let level: String
    @ObservedObject var cm: CourseModel
    @State private var run = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("\(level) 等級測驗")).font(.title3.weight(.bold))
                Text(L("生字、文法、閱讀、聽力。70% 或以上當合格。唔合格都可以繼續學下一級。")).font(.footnote).foregroundStyle(Theme.muted)
                if let t = cm.test(level) {
                    PracticeView(cm: cm, scope: "test-" + level, bank: t.items, passage: t.passage, size: 20, test: true) { s in cm.finishTest(level, score: s) } next: {
                        Button(L("叫 AI 出一份新測驗")) { Task { await cm.newTest(level); run = UUID() } }
                            .padding(.horizontal, 14).frame(height: 38).background(Theme.card, in: Capsule()).foregroundStyle(.white)
                    }
                    .id(run)
                } else if cm.busy == "test-" + level {
                    HStack(spacing: 8) { ProgressView(); Text(L("老師出緊題…")).foregroundStyle(Theme.muted) }
                } else {
                    let learnt = (Syllabus.lessons[level] ?? []).filter { cm.content($0.id) != nil }.count
                    Text(learnt == 0 ? L("你未開過呢級嘅課，都可以直接考，試下自己程度。") : L("會用你學過嘅 \(learnt) 課生字同成級文法出題。"))
                        .font(.subheadline).foregroundStyle(Theme.muted)
                    Button { Task { await cm.makeTest(level) } } label: {
                        Text(L("開始測驗")).font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                            .background(Theme.accent(.jp), in: Capsule()).foregroundStyle(.white)
                    }
                    .disabled(cm.busy != nil)
                }
                if !cm.msg.isEmpty { Text(cm.msg).font(.footnote).foregroundStyle(Theme.warn) }
            }
            .padding(16)
            .readable()
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            cm.msg = ""
            #if DEBUG
            if ProcessInfo.processInfo.environment["COURSE_STUB"] == "1", cm.test(level) == nil { Task { await cm.makeTest(level) } }
            #endif
        }
    }
}

struct CourseAbout: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("關於呢個課程")).font(.title3.weight(.bold))
                Text("""
                • 課程分 N5 → N4 → N3 → N2 → N1 五級，每級分課，每課有生字、文法、例句同練習，後面嘅課會用返前面學過嘅嘢。
                • 日本語能力試（JLPT）自 2010 年起冇公佈官方生字同文法表，所以每級內容係大約程度。
                • 課程大綱（課題同文法點名稱）係按一般公開嘅日文文法知識自己編排，冇抄任何教科書。
                • 每課嘅生字、文法解釋、例句、練習同每級測驗，已經預先寫好放喺 app 入面，一開就有，冇網都睇得，唔使用 AI。
                • 「＋ 多 15 個生字」同「叫 AI 出一份新測驗」係額外功能，要上網叫 AI 寫\(Server.isOn ? "，會計入每日 AI 用量" : "，會用你喺設定入嘅 API key")。
                • 內容由 AI 老師編寫同檢查過（讀音、重複生字、文法點、答案），但都可能有錯，有懷疑請再查字典。
                • 所有學習記錄（進度、分數、溫習卡）只存喺部機，跟 \(Pad.on ? "iPad" : "iPhone") 備份走，app 唔會自己刪。
                """).font(.subheadline).foregroundStyle(Theme.muted)
            }
            .padding(16)
            .readable()
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

/// Cantonese text that may hold Japanese with readings (友達[ともだち]): readings shown over those words only
struct MixedText: View {
    let s: String
    var size: CGFloat = 15
    var color: UIColor = .white
    var body: some View {
        if s.contains("[") {
            let p = Furigana.parse(s)
            RubyText(text: p.text, rb: p.pairs, size: size, color: color, onlyGiven: true)
        } else {
            Text(s).font(.system(size: size * Pad.k)).foregroundStyle(Color(color))
        }
    }
}


// MARK: practice sessions (build 40)

/// Picks what to practise from a lesson's (or level test's) question bank: 10 at random — the ones answered wrong
/// before come up more often — or all of them, or only the ones still answered wrong. Every time the questions come
/// in a new order with the options shuffled.
struct PracticeView<Next: View>: View {
    @ObservedObject var cm: CourseModel
    let scope: String
    let bank: [QuizItem]
    var passage = ""
    var size = 10
    /// a level test: always has 4 reading questions on the passage
    var test = false
    var onDone: (Int) -> Void
    @ViewBuilder var next: () -> Next
    @State private var session: [QuizItem]? = nil
    @State private var run = UUID()

    private var wrong: [QuizItem] { bank.filter { cm.missCount(scope, $0) > 0 } }

    var body: some View {
        if let s = session {
            QuizView(items: s, passage: passage, onAnswer: { q, ok in cm.record(scope, q, right: ok) }, onDone: onDone) {
                HStack(spacing: 10) {
                    chip(L("再做 \(min(size, bank.count)) 題")) { start(random()) }
                    chip(L("揀其他")) { session = nil }
                }
                next()
            }
            .id(run)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("題庫有 \(bank.count) 題。每次隨機抽，次序同答案位置都會打亂；答錯過嘅會多啲出。"))
                    .font(.footnote).foregroundStyle(Theme.muted)
                big(L("隨機 \(min(size, bank.count)) 題"), Theme.accent(.jp)) { start(random()) }
                big(L("全部題目（\(bank.count) 題）"), Theme.card) { start(allInOrder()) }
                let w = wrong
                if !w.isEmpty { big(L("只做答錯過嘅題目（\(w.count) 題）"), Theme.card) { start(w.shuffled()) } }
            }
        }
    }

    private func random() -> [QuizItem] {
        let miss = { (q: QuizItem) in cm.missCount(scope, q) }
        if test {
            let reads = bank.filter { $0.kind == "read" }, rest = bank.filter { $0.kind != "read" }
            let r = Practice.draw(reads, n: 4, misses: miss)
            return Practice.draw(rest, n: size - r.count, misses: miss).shuffled() + r
        }
        return Practice.draw(bank, n: size, misses: miss).shuffled()
    }
    private func allInOrder() -> [QuizItem] {
        #if DEBUG
        // simulator check: COURSE_ORDER_FIRST=1 puts the sentence-order questions first
        if ProcessInfo.processInfo.environment["COURSE_ORDER_FIRST"] != nil {
            return bank.filter { $0.kind == "order" } + bank.filter { $0.kind != "order" }
        }
        #endif
        return bank.shuffled()
    }
    private func start(_ items: [QuizItem]) { session = items.map { $0.shuffled() }; run = UUID() }

    private func big(_ t: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                .background(c, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
        }
    }
    private func chip(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(t, action: a).padding(.horizontal, 14).frame(height: 38).background(Theme.card, in: Capsule()).foregroundStyle(.white)
    }
}

/// Put the pieces of a sentence in order: tap a piece to add it, tap it again in the answer to take it back.
struct OrderQuestion: View {
    let q: QuizItem
    let answered: Bool
    var onCheck: (Bool) -> Void
    @State private var pool: [Int] = []     // indexes into q.parts, shuffled
    @State private var chosen: [Int] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowRow(items: chosen, empty: L("撳下面嘅字，排成一句")) { k in
                if !answered { chosen.removeAll { $0 == k } }
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .background(Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            if !answered {
                FlowRow(items: pool.filter { !chosen.contains($0) }, empty: "") { k in chosen.append(k) }
                Button(L("對答案")) { check() }
                    .font(.headline).padding(.horizontal, 18).frame(height: 42)
                    .background(chosen.count == q.parts.count ? Theme.accent(.jp) : Theme.card, in: Capsule()).foregroundStyle(.white)
                    .disabled(chosen.count != q.parts.count)
            }
        }
        .onAppear { if pool.isEmpty { pool = Array(q.parts.indices).shuffled() } }
    }

    private func check() {
        // pieces that read the same are interchangeable
        let made = chosen.map { Furigana.parse(q.parts[$0]).text }.joined()
        onCheck(made == q.parts.map { Furigana.parse($0).text }.joined())
    }

    private func FlowRow(items: [Int], empty: String, tap: @escaping (Int) -> Void) -> some View {
        WrapLayout(spacing: 8) {
            if items.isEmpty && !empty.isEmpty { Text(empty).font(.footnote).foregroundStyle(Theme.muted) }
            ForEach(items, id: \.self) { k in
                Button { tap(k) } label: {
                    MixedText(s: q.parts[k], size: 18)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// lays its children out left to right, wrapping onto new lines
struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > w { x = 0; y += line + spacing; line = 0 }
            x += s.width + spacing; line = max(line, s.height); maxX = max(maxX, x)
        }
        return CGSize(width: min(w, maxX), height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > b.minX && x + s.width > b.maxX { x = b.minX; y += line + spacing; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; line = max(line, s.height)
        }
    }
}
