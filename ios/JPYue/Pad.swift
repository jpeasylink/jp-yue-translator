import SwiftUI

// MARK: iPad (build 81): the same app on the large screen, upright or on its side. On an iPhone nothing here changes anything:
// the size is always .phone there. A narrow iPad window (side by side with another app) also gets the iPhone layout.

enum PadSize {
    case phone
    /// an iPad held upright, or a middle-sized window: one column of a comfortable width
    case tall
    /// an iPad on its side: two columns where a page has two things to show
    case wide

    static func of(_ s: CGSize) -> PadSize {
        guard Pad.on, s.width >= 700 else { return .phone }
        return s.width >= 900 && s.width > s.height ? .wide : .tall
    }
}

enum Pad {
    static let on = UIDevice.current.userInterfaceIdiom == .pad
    /// Japanese text is drawn this much larger: an iPad is read from further away
    static let k: CGFloat = on ? 1.15 : 1

    /// UI wording that names the phone
    static func words(_ s: String) -> String {
        guard on else { return s }
        var s = s
        for (a, b) in [("iPhone", "iPad"), ("呢部電話", "呢部 iPad"), ("電話喇叭", " iPad 喇叭"), ("電話本身", " iPad 本身"),
                       ("這支手機", "這台 iPad"), ("手機喇叭", " iPad 喇叭"), ("手機本身", " iPad 本身"), ("手機裡", " iPad 裡"), ("手機入面", " iPad 入面"),
                       ("this phone", "this iPad"), ("the phone speaker", "the iPad speaker"), ("The phone's", "The iPad's"), ("on the phone", "on the iPad")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        return s
    }
}

extension EnvironmentValues {
    @Entry var pad = PadSize.phone
}

/// measures the window and tells every page (and the sheets over them)
private struct PadRoot: ViewModifier {
    @State private var size = PadSize.of(UIScreen.main.bounds.size)
    func body(content: Content) -> some View {
        content
            .environment(\.pad, size)
            // text one step or two larger than on the phone, unless the user has it larger already
            .transformEnvironment(\.dynamicTypeSize) { if Pad.on, $0 < .xLarge { $0 = .xLarge } }
            // the whole window, also behind the keyboard: the keyboard coming up must not count as turning the iPad
            .background {
                Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { if $0.width > 0 { size = .of($0) } }
                    .ignoresSafeArea()
            }
    }
}

/// a column of at most this width, in the middle of the page
private struct Readable: ViewModifier {
    @Environment(\.pad) private var pad
    let width: CGFloat
    func body(content: Content) -> some View {
        content.frame(maxWidth: pad == .phone ? nil : width).frame(maxWidth: pad == .phone ? nil : .infinity)
    }
}

extension View {
    func padRoot() -> some View { modifier(PadRoot()) }
    func readable(_ width: CGFloat = 760) -> some View { modifier(Readable(width: width)) }

    /// clear of the window buttons iPadOS puts in the top left corner of a window that is not full screen
    @ViewBuilder func clearOfWindowButtons() -> some View {
        if #available(iOS 26.0, *), Pad.on { containerCornerOffset(.leading, sizeToFit: false) } else { self }
    }
}

/// cards under each other; two beside each other on an iPad
struct CardList<Content: View>: View {
    @Environment(\.pad) private var pad
    @ViewBuilder let content: Content
    var body: some View {
        if pad == .phone { LazyVStack(alignment: .leading, spacing: 10) { content } }
        else { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2), alignment: .leading, spacing: 12) { content } }
    }
}

/// two columns with a line between them, each scrolling by itself; the left one is `width` wide
struct PadColumns<A: View, B: View>: View {
    var width: CGFloat = 380
    @ViewBuilder let left: A
    @ViewBuilder let right: B
    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: width)
            Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1).ignoresSafeArea(edges: .bottom)
            right.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// what the right column says while it has nothing to show
struct PadEmpty: View {
    let icon: String, text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40))
            Text(text).font(.body).multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.faint)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// the translator with both halves the right way up on an iPad on its side: the bar on top, the two halves beside each other.
/// Children: the other person's half, the bar, my half (the order they have under each other)
struct SideBySide: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let bar = subviews[1].sizeThatFits(ProposedViewSize(width: b.width, height: nil)).height
        let gap: CGFloat = 6
        let half = ProposedViewSize(width: (b.width - gap) / 2, height: max(0, b.height - bar))
        subviews[1].place(at: b.origin, proposal: ProposedViewSize(width: b.width, height: bar))
        subviews[0].place(at: CGPoint(x: b.minX, y: b.minY + bar), proposal: half)
        subviews[2].place(at: CGPoint(x: b.midX + gap / 2, y: b.minY + bar), proposal: half)
    }
}
