import SwiftUI

// MARK: 主頁 (build 42): every part of the app as a big tile; each page has 「‹ 主頁」 back here

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    let open: (Int) -> Void
    let history: () -> Void
    let settings: () -> Void
    @State private var due = 0
    @State private var cont = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("日粵翻譯")).font(.largeTitle.weight(.bold))
                    Text(L("揀你想用嘅功能")).font(.subheadline).foregroundStyle(Theme.muted)
                    // build 50: the language in use; tap to change it in 設定
                    Button { settings() } label: {
                        Text("🌐 " + Me.choice.name + (Me.choice == .en ? "" : "　" + Me.choice.detail))
                            .font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Theme.card, in: Capsule()).foregroundStyle(.white)
                    }
                    .padding(.top, 4)
                }
                .padding(.top, 8).padding(.bottom, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    tile("🗣", L("翻譯"), L("面對面日文⇄廣東話即時翻譯"), lastConvo, Theme.accent(.jp)) { open(0) }
                    tile("📝", L("會話準備"), L("未開口之前，問定點講"), nil, nil) { open(1) }
                    tile("📺", L("字幕"), L("聽住對方講，即時出字幕"), nil, nil) { open(2) }
                    tile("🎌", L("學日文"), L("揀個場景，AI 老師陪你練"), nil, nil) { open(3) }
                    tile("📚", L("日文課程"), L("N5 到 N1，生字、文法、練習"), courseLine, Theme.accent(.hk)) { open(4) }
                    tile("🕐", L("對話記錄"), L("按日期時間睇返以前講過咩"), nil, nil) { history() }
                    tile("⚙️", L("設定"), L("API key、聲音、語速等"), nil, nil) { settings() }
                }
            }
            .padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear(perform: refresh)
    }

    private var lastConvo: String? {
        guard let d = model.convos.map(\.date).max() else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: Me.lang == .en ? "en_US" : "zh_Hant_HK")
        f.dateFormat = Calendar.current.isDateInToday(d) ? L("'今日' HH:mm") : L("M月d日 HH:mm")
        return L("上次對話：\(f.string(from: d))")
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
        if let l = cm.continueLesson { cont = L("\(l.level) 第\(l.n)課") } else { cont = "" }
    }

    private func tile(_ icon: String, _ name: String, _ desc: String, _ status: String?, _ tint: Color?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(icon).font(.system(size: 34))
                Text(name).font(.title3.weight(.bold)).foregroundStyle(.white)
                Text(desc).font(.footnote).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let status {
                    Text(status).font(.caption.weight(.semibold)).foregroundStyle(tint ?? .white)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke((tint ?? .white).opacity(tint == nil ? 0.08 : 0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
