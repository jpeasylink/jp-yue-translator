import SwiftUI

// MARK: 主頁 (build 42): every part of the app as a card; each page has 「‹ 主頁」 back here
// build 82: 翻譯 is the large coloured card, the four ways to learn have a colour each, 對話記錄 and 設定 are small

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    let open: (Int) -> Void
    let history: () -> Void
    let settings: () -> Void
    let dict: () -> Void
    @State private var due = 0
    @State private var cont = ""
    @Environment(\.pad) private var pad
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: gap) {
                header
                if pad == .wide {
                    row { translate; prep }
                } else {
                    row { translate }
                    row { prep }
                }
                Text(L("學日文")).font(.headline).foregroundStyle(Theme.muted)
                    .padding(.top, 8).accessibilityAddTraits(.isHeader)
                if pad == .wide {
                    row { course; practice; chat; dictionary }
                } else {
                    row { course; practice }
                    row { chat; dictionary }
                }
                row {
                    small("clock.arrow.circlepath", L("對話記錄"), history)
                    small("gearshape", L("設定"), settings)
                }
                .padding(.top, 8)
            }
            .padding(pad == .phone ? 16 : 28)
            .readable(1240)
        }
        .scrollBounceBehavior(.basedOnSize)
        // build 82: what scrolls up goes behind a plain strip, not through the clock
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.bg) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear(perform: refresh)
    }

    // MARK: header

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { title; Spacer(minLength: 0); language }
            VStack(alignment: .leading, spacing: 8) { title; language }
        }
        .padding(.bottom, 4)
    }
    private var title: some View {
        Text(L("開口日文")).font(.largeTitle.weight(.bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
    /// build 50: the language in use; tap to change it in 設定
    private var language: some View {
        Button { settings() } label: {
            Label(Me.choice.name + (Me.choice == .en ? "" : "　" + Me.choice.detail), systemImage: "globe")
                .font(.footnote.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.card, in: Capsule()).foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    // MARK: the features

    /// what the app is opened for most: the one filled card
    private var translate: some View {
        Button { open(0) } label: {
            HStack(spacing: pad == .phone ? 14 : 20) {
                badge("bubble.left.and.bubble.right.fill", .white, size: big)
                texts(L("翻譯"), L("面對面日文⇄廣東話即時翻譯"), lastConvo, title: pad == .phone ? .title2 : .title, desc: .white.opacity(0.85), status: .white)
                Spacer(minLength: 0)
            }
            .card(Theme.hero, pad, minHeight: topHeight)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
    private var prep: some View {
        Button { open(1) } label: {
            HStack(spacing: pad == .phone ? 14 : 20) {
                badge("list.bullet.clipboard.fill", Theme.accent(.hk), size: pad == .wide ? big : normal)
                texts(L("會話準備"), L("預先準備問題同對方可能嘅回答"), nil, status: .white)
                Spacer(minLength: 0)
            }
            .card(Theme.card, pad, minHeight: pad == .wide ? topHeight : 0)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
    private var course: some View {
        tile("book.closed.fill", L("日文課程"), L("N5 到 N1 同進階專題，生字、文法、練習"), courseLine, Theme.amber) { open(3) }
    }
    private var practice: some View {
        tile("person.2.wave.2.fill", L("語音對話練習"), L("揀場景，同 AI 老師用把聲做日文會話練習"), lastPractice, Theme.violet) { open(2) }
    }
    private var chat: some View {
        tile("face.smiling.inverse", L("日文傾偈"), L("用日文同 AI 閒聊，可以揀朋友或者敬語，佢會記得你"), nil, Theme.pink) { open(4) }
    }
    private var dictionary: some View {
        tile("character.book.closed.fill.ja", L("字典"), L("唔使上網查日文單字，有讀音同發聲"), nil, Theme.teal) { dict() }
    }

    // MARK: sizes

    private var gap: CGFloat { pad == .phone ? 12 : 18 }
    private var normal: CGFloat { pad == .phone ? 40 : 60 }
    private var big: CGFloat { pad == .phone ? 52 : 72 }
    private var topHeight: CGFloat { pad == .phone ? 0 : pad == .wide ? 150 : 130 }
    /// iPad: the four tiles take what is left of the screen
    private var tileHeight: CGFloat {
        switch pad {
        case .phone: 0
        case .tall: min(270, max(190, (height - 620) / 2))
        case .wide: min(330, max(200, height - 480))
        }
    }

    private var lastConvo: String? {
        guard let d = model.convos.map(\.date).max() else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: Me.lang == .en ? "en_US" : "zh_Hant_HK")
        f.dateFormat = Calendar.current.isDateInToday(d) ? L("'今日' HH:mm") : L("M月d日 HH:mm")
        return L("上次對話：\(f.string(from: d))")
    }

    private var lastPractice: String? {
        LearnModel.shared.saved.first.map { L("繼續：\($0.topic)") }
    }

    private var courseLine: String? {
        var s: [String] = []
        if due > 0 { s.append(L("今日要溫 \(due) 張")) }
        if !cont.isEmpty { s.append(L("繼續：\(cont)")) }
        return s.isEmpty ? nil : s.joined(separator: "\n")
    }

    private func refresh() {
        let cm = CourseModel()
        due = cm.dueCards.count
        if let l = cm.continueLesson { cont = L("\(Syllabus.name(l.level)) 第\(l.n)課") } else { cont = "" }
    }

    // MARK: building blocks

    /// cards beside each other, all as tall as the tallest
    private func row<C: View>(@ViewBuilder _ cards: () -> C) -> some View {
        HStack(alignment: .top, spacing: gap) { cards() }.fixedSize(horizontal: false, vertical: true)
    }

    private func badge(_ icon: String, _ tint: Color, size: CGFloat) -> some View {
        Image(systemName: icon).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }

    private func texts(_ name: String, _ desc: String, _ status: String?, title: Font? = nil, desc descColor: Color = Theme.muted, status statusColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font((title ?? (pad == .phone ? .headline : .title3)).weight(.bold)).foregroundStyle(.white)
            Text(desc).font(pad == .phone ? .footnote : .subheadline).foregroundStyle(descColor)
            if let status { Text(status).font((pad == .phone ? Font.caption : .footnote).weight(.semibold)).foregroundStyle(statusColor).padding(.top, 2) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ icon: String, _ name: String, _ desc: String, _ status: String?, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: pad == .phone ? 10 : 16) {
                badge(icon, tint, size: normal)
                // iPad: the words stand at the bottom of the taller tile
                if pad != .phone { Spacer(minLength: 0) }
                texts(name, desc, status, status: tint)
            }
            .card(Theme.card, pad, minHeight: tileHeight, .topLeading)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private func small(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(Theme.muted)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .card(Theme.card, pad, minHeight: 0)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

private extension View {
    func card<S: ShapeStyle>(_ fill: S, _ pad: PadSize, minHeight: CGFloat, _ alignment: Alignment = .leading) -> some View {
        padding(pad == .phone ? 14 : 20)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: alignment)
            .background(fill, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}
