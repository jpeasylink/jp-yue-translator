import SwiftUI

// MARK: 主頁 (build 42): every part of the app as a big tile; each page has 「‹ 主頁」 back here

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
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("日粵翻譯")).font(.largeTitle.weight(.bold))
                    Text(L("揀你想用嘅功能")).font(.subheadline).foregroundStyle(Theme.muted)
                    // build 50: the language in use; tap to change it in 設定
                    Button { settings() } label: {
                        Label(Me.choice.name + (Me.choice == .en ? "" : "　" + Me.choice.detail), systemImage: "globe")
                            .font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Theme.card, in: Capsule()).foregroundStyle(.white)
                    }
                    .padding(.top, 4)
                }
                .padding(.top, 8).padding(.bottom, 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
                    tile("bubble.left.and.bubble.right", L("翻譯"), L("面對面日文⇄廣東話即時翻譯"), lastConvo, Theme.accent(.jp)) { open(0) }
                    tile("list.bullet.clipboard", L("會話準備"), L("預先準備問題同對方可能嘅回答"), nil, nil) { open(1) }
                    tile("person.2.wave.2", L("語音對話練習"), L("揀場景，同 AI 老師用把聲做日文會話練習"), lastPractice, Theme.accent(.jp)) { open(2) }
                    tile("face.smiling", L("日文傾偈"), L("用日文同 AI 閒聊，可以揀朋友或者敬語，佢會記得你"), nil, nil) { open(4) }
                    tile("book.closed", L("日文課程"), L("N5 到 N1 同進階專題，生字、文法、練習"), courseLine, Theme.accent(.hk)) { open(3) }
                    tile("character.book.closed.ja", L("字典"), L("唔使上網查日文單字，有讀音同發聲"), nil, nil) { dict() }
                    tile("clock.arrow.circlepath", L("對話記錄"), L("按日期查看以往嘅翻譯對話"), nil, nil) { history() }
                    tile("gearshape", L("設定"), Server.isOn ? L("語言、聲音同語速") : L("語言、API key、聲音同語速"), nil, nil) { settings() }
                }
            }
            .padding(pad == .phone ? 16 : 28)
            .readable(1240)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear(perform: refresh)
    }

    // iPad: 2 × 4 tiles upright, 4 × 2 on its side, tall enough to fill the screen
    private var columns: Int { pad == .wide ? 4 : 2 }
    private var gap: CGFloat { pad == .phone ? 12 : 18 }
    private var tileHeight: CGFloat {
        guard pad != .phone else { return 150 }
        let rows = CGFloat(8 / columns)
        return min(300, max(150, (height - 210 - gap * (rows - 1)) / rows - 40))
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

    private func tile(_ icon: String, _ name: String, _ desc: String, _ status: String?, _ tint: Color?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.system(size: pad == .phone ? 28 : 40, weight: .regular)).foregroundStyle(tint ?? Theme.muted).frame(height: pad == .phone ? 34 : 52)
                Text(name).font(.title3.weight(.bold)).foregroundStyle(.white)
                Text(desc).font(.footnote).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let status {
                    Text(status).font(.caption.weight(.semibold)).foregroundStyle(tint ?? .white)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: tileHeight, alignment: .topLeading)
            .padding(pad == .phone ? 14 : 20)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke((tint ?? .white).opacity(tint == nil ? 0.08 : 0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
