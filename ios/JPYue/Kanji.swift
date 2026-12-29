import SwiftUI

// MARK: kanji readings, stroke order and pitch accent on a dictionary page (build 73)

/// the reading with a line over its high morae, stepping down where the voice drops
struct PitchView: View {
    let p: Pitch
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Array(p.morae.enumerated()), id: \.offset) { i, m in
                    Text(m).font(.body).padding(.top, 5).padding(.horizontal, 1.5)
                        .overlay(alignment: .top) { if p.high(i) { Theme.warn.frame(height: 1.5) } }
                        // the voice goes up before this mora, or down after it
                        .overlay(alignment: .topLeading) { if p.high(i), i > 0, !p.high(i - 1) { Theme.warn.frame(width: 1.5, height: 9) } }
                        .overlay(alignment: .topTrailing) { if p.drop == i + 1 { Theme.warn.frame(width: 1.5, height: 9) } }
                }
            }
            Text("\(kind) [\(p.drop)]").font(.caption).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("音調：\(kind)") + " \(p.drop)")
    }
    private var kind: String {
        p.drop == 0 ? L("平板型") : p.drop == 1 ? L("頭高型") : p.drop == p.morae.count ? L("尾高型") : L("中高型")
    }
}

struct KanjiCard: View {
    let k: DictKanji
    @State private var open = false
    /// strokes written so far
    @State private var done = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { open.toggle() }
                if open { write() }
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    Text(k.c).font(.system(size: 40)).environment(\.locale, Locale(identifier: "ja")).foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 4) {
                        if !k.on.isEmpty { line(L("音讀"), Self.readings(k.on)) }
                        if !k.kun.isEmpty { line(L("訓讀"), Self.readings(k.kun)) }
                        Text(facts).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    if !k.paths.isEmpty { Image(systemName: open ? "chevron.up" : "chevron.down").font(.footnote).foregroundStyle(Theme.muted) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(k.paths.isEmpty)
            .accessibilityHint(k.paths.isEmpty ? "" : L("睇筆順"))
            if open {
                let shapes = k.paths.map(SVGPath.path)
                VStack(spacing: 10) {
                    ZStack {
                        grid
                        ForEach(shapes.indices, id: \.self) { i in
                            StrokeShape(path: shapes[i], n: Double(i), done: Double(shapes.count)).stroke(Color.white.opacity(0.13), style: pen(170))
                            StrokeShape(path: shapes[i], n: Double(i), done: done).stroke(Color.white, style: pen(170))
                        }
                    }
                    .frame(width: 170, height: 170)
                    CourseChip(t: L("再寫一次"), icon: "arrow.counterclockwise") { write() }
                }
                .frame(maxWidth: .infinity)
                // one picture per stroke, the new one in colour
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 6)], spacing: 6) {
                    ForEach(shapes.indices, id: \.self) { n in
                        ZStack {
                            grid
                            ForEach(0...n, id: \.self) { i in
                                StrokeShape(path: shapes[i], n: 0, done: 1).stroke(i == n ? Theme.warn : Color.white.opacity(0.75), style: pen(46))
                            }
                        }
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }

    private func pen(_ size: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: size * 0.036, lineCap: .round, lineJoin: .round) }
    private var grid: some View {
        GeometryReader { g in
            Path { p in
                let w = g.size.width, h = g.size.height
                p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
                p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
            }
            .stroke(Color.white.opacity(0.12), lineWidth: 0.7)
        }
    }
    private var facts: String {
        var out = [L("\(k.strokes) 劃")]
        if (1...6).contains(k.grade) { out.append(L("日本小學 \(k.grade) 年級")) } else if k.grade == 8 { out.append(L("日本中學常用漢字")) }
        if Me.lang == .en, !k.en.isEmpty { out.append(k.en) }
        return out.joined(separator: "　")
    }
    /// "た.べる -と.ばす" → た（べる）: the part in brackets is written in kana. Readings only used inside other words (-) go when there are others
    static func readings(_ s: String) -> String {
        let all = s.components(separatedBy: " "), own = all.filter { !$0.hasPrefix("-") && !$0.hasSuffix("-") }
        return (own.isEmpty ? all : own).map { r in
            let f = r.components(separatedBy: ".")
            return f.count == 2 ? "\(f[0])（\(f[1])）" : r
        }.joined(separator: "、")
    }
    private func line(_ t: String, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(t).font(.caption).foregroundStyle(Theme.accent(.jp))
            Text(s).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.leading)
        }
    }
    private func write() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { done = 0 }
        DispatchQueue.main.async { withAnimation(.linear(duration: Double(k.paths.count) * 0.55)) { done = Double(k.paths.count) } }
    }
}

/// stroke number n of a kanji, drawn as far as `done` strokes have got
struct StrokeShape: Shape {
    let path: Path
    let n: Double
    var done: Double
    var animatableData: Double { get { done } set { done = newValue } }
    func path(in r: CGRect) -> Path {
        // a short rest between strokes
        let t = min(1, max(0, (done - n) / 0.8))
        guard t > 0 else { return Path() }
        return (t < 1 ? path.trimmedPath(from: 0, to: t) : path).applying(CGAffineTransform(scaleX: r.width / 109, y: r.height / 109))
    }
}

/// the few SVG path commands KanjiVG uses: M m C c S s
enum SVGPath {
    static func path(_ d: String) -> Path {
        var p = Path()
        var cmd: Character = "M", nums: [CGFloat] = [], num = ""
        var at = CGPoint.zero, ctrl = CGPoint.zero
        func end() { if let v = Double(num) { nums.append(CGFloat(v)) }; num = "" }
        func run() {
            let rel = cmd.isLowercase
            func pt(_ i: Int) -> CGPoint { CGPoint(x: nums[i] + (rel ? at.x : 0), y: nums[i + 1] + (rel ? at.y : 0)) }
            switch cmd {
            case "M", "m":
                if nums.count >= 2 { at = pt(0); ctrl = at; p.move(to: at); nums.removeFirst(2) }
            case "C", "c":
                while nums.count >= 6 { let a = pt(0), b = pt(2), e = pt(4); p.addCurve(to: e, control1: a, control2: b); ctrl = b; at = e; nums.removeFirst(6) }
            case "S", "s":
                while nums.count >= 4 {
                    let a = CGPoint(x: 2 * at.x - ctrl.x, y: 2 * at.y - ctrl.y), b = pt(0), e = pt(2)
                    p.addCurve(to: e, control1: a, control2: b); ctrl = b; at = e; nums.removeFirst(4)
                }
            default: break
            }
            nums = []
        }
        for c in d {
            if c.isLetter { end(); run(); cmd = c }
            else if c == "," || c.isWhitespace { end() }
            else if c == "-" { end(); num = "-" }
            else if c == ".", num.contains(".") { end(); num = "." }
            else { num.append(c) }
        }
        end(); run()
        return p
    }
}
