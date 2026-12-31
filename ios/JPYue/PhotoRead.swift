import SwiftUI
import UIKit
import PhotosUI
import Vision
import AVFoundation

// MARK: 相片認字 (build 78): the Japanese in a photo, read on the phone by Apple's Vision; a tap on a word looks it up

/// a piece of text that belongs together (a line, or the lines of a paragraph), and where each character is in the photo
struct PhotoText: Identifiable {
    struct Mark { let range: NSRange; let quad: [CGPoint] }   // corners from 0 to 1, from the top left
    let id = UUID()
    let read: String
    let marks: [Mark]
    /// the text after the user's corrections
    var text: String

    /// a place in the text as read → the same place in the corrected text
    func place(_ at: Int) -> Int? {
        let a = Array(read.utf16), b = Array(text.utf16)
        guard !b.isEmpty else { return nil }
        let pre = zip(a, b).prefix { $0 == $1 }.count
        if at < pre { return at }
        let suf = min(zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count, min(a.count, b.count) - pre)
        if at >= a.count - suf { return b.count - (a.count - at) }
        return min(at, max(pre, b.count - suf - 1), b.count - 1)
    }
}

enum PhotoReader {
    struct Line { let text: String; let marks: [PhotoText.Mark]; let box: CGRect; var group: Int }

    static func read(_ image: CGImage) async throws -> [PhotoText] {
        var best: [Line] = []
        var problem: Error?
        do { best = try await plain(image) } catch { problem = error }
        if #available(iOS 26.0, *) {
            // reads vertical text too, and knows which lines make a paragraph; now and then it misses the end of a slanted line
            do {
                let doc = try await document(image)
                if count(doc) >= count(best) { best = doc }
                problem = nil
            } catch { if best.isEmpty { problem = error } }
        }
        if best.isEmpty, let problem { throw problem }
        return join(best)
    }

    private static func count(_ l: [Line]) -> Int { l.reduce(0) { $0 + $1.text.filter { !$0.isWhitespace }.count } }

    /// once as the phone likes it; if that fails (it does in the simulator) once more on the CPU
    private static func perform<R: ImageProcessingRequest>(_ r: R, _ image: CGImage) async throws -> R.Result {
        do { return try await r.perform(on: image) } catch {
            var r = r
            for (stage, devices) in r.supportedComputeStageDevices {
                if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) { r.setComputeDevice(cpu, for: stage) }
            }
            return try await r.perform(on: image)
        }
    }

    private static func plain(_ image: CGImage) async throws -> [Line] {
        var r = RecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = true
        r.recognitionLanguages = [Locale.Language(identifier: "ja-JP")]
        return try await perform(r, image).enumerated().compactMap { line($1, $0) }
    }

    @available(iOS 26.0, *)
    private static func document(_ image: CGImage) async throws -> [Line] {
        var r = RecognizeDocumentsRequest()
        r.textRecognitionOptions.recognitionLanguages = [Locale.Language(identifier: "ja-JP")]
        guard let d = try await perform(r, image).first?.document else { return [] }
        let paragraphs = d.paragraphs.map { $0.lines.map(\.boundingBox.cgRect) }
        return d.text.lines.enumerated().compactMap { n, o in
            line(o, paragraphs.firstIndex { $0.contains(o.boundingBox.cgRect) } ?? 10_000 + n)
        }
    }

    private static func line(_ o: RecognizedTextObservation, _ group: Int) -> Line? {
        guard let c = o.topCandidates(1).first, !c.string.isEmpty else { return nil }
        let s = c.string
        var marks: [PhotoText.Mark] = []
        for i in s.indices where !s[i].isWhitespace {
            let r = i..<s.index(after: i)
            guard let b = c.boundingBox(for: r) else { continue }
            let quad = [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
            marks.append(.init(range: NSRange(r, in: s), quad: quad))
        }
        return Line(text: s, marks: marks, box: o.boundingBox.cgRect, group: group)
    }

    /// a word can run on from one line to the next: lines of one paragraph are put together where the line is full
    static func join(_ lines: [Line]) -> [PhotoText] {
        func length(_ l: Line) -> CGFloat { max(l.box.width, l.box.height) }
        var out: [PhotoText] = []
        var text = "", marks: [PhotoText.Mark] = []
        func close() {
            if !text.isEmpty { out.append(PhotoText(read: text, marks: marks, text: text)) }
            text = ""; marks = []
        }
        for (n, l) in lines.enumerated() {
            // Latin words at the join need a gap
            if let a = text.last, let b = l.text.first, a.isASCII, b.isASCII { text += " " }
            let off = text.utf16.count
            text += l.text
            marks += l.marks.map { .init(range: NSRange(location: $0.range.location + off, length: $0.range.length), quad: $0.quad) }
            let full = lines.filter { $0.group == l.group }.map(length).max() ?? 0
            if n + 1 == lines.count || lines[n + 1].group != l.group || length(l) < full * 0.85 || "。！？!?」".contains(l.text.last!) { close() }
        }
        return out
    }
}

/// the photo upright, and not larger than needed
struct ReadPhoto: Identifiable, Hashable {
    let id = UUID()
    let image: UIImage
    init(_ i: UIImage, turned: Bool = false) {
        let k = min(1, 4096 / max(i.size.width * i.scale, i.size.height * i.scale, 1)) * i.scale
        let s = CGSize(width: (i.size.width * k).rounded(), height: (i.size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = true
        image = UIGraphicsImageRenderer(size: turned ? CGSize(width: s.height, height: s.width) : s, format: f).image { c in
            if turned { c.cgContext.translateBy(x: s.height, y: 0); c.cgContext.rotate(by: .pi / 2) }
            i.draw(in: CGRect(origin: .zero, size: s))
        }
    }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct PhotoReadView: View {
    @EnvironmentObject var model: AppModel
    @State var photo: ReadPhoto
    @State private var texts: [PhotoText] = []
    @State private var state = Phase.reading
    @State private var hit: JaText.Hit?
    @State private var picked: [[CGPoint]] = []
    @State private var editing: PhotoText?
    @Environment(\.pad) private var pad

    enum Phase { case reading, done, failed }

    var body: some View {
        GeometryReader { g in
            // build 81: an iPad on its side has the photo on the left, the text on the right
            let layout = pad == .wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                PhotoCanvas(image: photo.image, marks: texts.flatMap(\.marks).map(\.quad), picked: picked, onTap: tapped)
                    .id(photo.id)
                    .frame(width: pad == .wide ? g.size.width * 0.58 : nil, height: pad == .wide ? nil : g.size.height * 0.5)
                    .clipped()
                    .overlay { if state == .reading { ProgressView(L("認緊字")).padding(16).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12)) } }
                    .accessibilityLabel(L("相片"))
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if state == .failed { note(L("認字失敗，請再試一次。")) }
                        else if state == .done && texts.isEmpty { note(L("張相入面認唔到日文字。可以影近啲、影光啲，或者將張相轉正再試。")) }
                        else if state == .done { note(L("撳相入面或者下面嘅字就可以查字典。用兩隻手指可以放大張相。認錯咗可以撳鉛筆改。")) }
                        ForEach(texts) { t in
                            HStack(spacing: 8) {
                                JaText(text: t.text, rb: nil, size: 19)
                                Button { editing = t } label: { Image(systemName: "pencil").frame(width: 40, height: 40).contentShape(Rectangle()) }
                                    .foregroundStyle(Theme.muted).accessibilityLabel(L("改字"))
                            }
                            .padding(.leading, 12).padding(.vertical, 6)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(16)
                    .readable()
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(L("相片認字"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { texts = []; picked = []; photo = ReadPhoto(photo.image, turned: true) } label: { Image(systemName: "rotate.right") }
                    .disabled(state == .reading).accessibilityLabel(L("轉相"))
            }
        }
        .task(id: photo.id) {
            state = .reading
            guard let cg = photo.image.cgImage else { state = .failed; return }
            do {
                let r = try await Task.detached(priority: .userInitiated) { try await PhotoReader.read(cg) }.value
                guard !Task.isCancelled else { return }
                texts = r; state = .done
            } catch { if !Task.isCancelled { state = .failed } }
        }
        .wordSheet($hit)
        .onChange(of: hit == nil) { _, gone in if gone { picked = [] } }
        .sheet(item: $editing) { t in
            PhotoTextEditor(text: t.text) { new in
                guard let i = texts.firstIndex(where: { $0.id == t.id }) else { return }
                if new.isEmpty { texts.remove(at: i) } else { texts[i].text = new }
            }
        }
    }

    private func note(_ s: String) -> some View { Text(s).font(.footnote).foregroundStyle(Theme.muted) }

    /// n: the character tapped, counted over all the texts
    private func tapped(_ n: Int) {
        var n = n
        for t in texts {
            guard n >= t.marks.count else {
                let m = t.marks[n]
                guard let at = t.place(m.range.location) else { return }
                Task {
                    guard let w = await DictDB.shared.word(in: t.text, at: at, rb: nil) else { return }
                    // the whole word lights up; in corrected text only the character tapped
                    var r = m.range
                    if t.text == t.read {
                        let ns = t.text as NSString
                        var from = 0
                        while from < ns.length {
                            let f = ns.range(of: w.surface, range: NSRange(location: from, length: ns.length - from))
                            if f.location == NSNotFound { break }
                            if NSLocationInRange(at, f) { r = f; break }
                            from = f.location + 1
                        }
                    }
                    picked = t.marks.filter { NSIntersectionRange($0.range, r).length > 0 }.map(\.quad)
                    hit = JaText.Hit(surface: w.surface, entries: w.entries)
                }
                return
            }
            n -= t.marks.count
        }
    }
}

/// the photo: pinch to zoom, the characters found are marked, a tap gives the nearest one
struct PhotoCanvas: UIViewRepresentable {
    let image: UIImage
    let marks: [[CGPoint]]
    let picked: [[CGPoint]]
    let onTap: (Int) -> Void

    final class Canvas: UIScrollView, UIScrollViewDelegate {
        let photo = UIImageView()
        let found = CAShapeLayer(), chosen = CAShapeLayer()
        var marks: [[CGPoint]] = [], picked: [[CGPoint]] = []
        var onTap: ((Int) -> Void)?
        private var laid = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            delegate = self
            maximumZoomScale = 8
            showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            backgroundColor = .black
            found.fillColor = UIColor.systemYellow.withAlphaComponent(0.16).cgColor
            chosen.fillColor = UIColor.systemYellow.withAlphaComponent(0.5).cgColor
            photo.layer.addSublayer(found); photo.layer.addSublayer(chosen)
            addSubview(photo)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        }
        required init?(coder: NSCoder) { fatalError() }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { centre() }
        private func centre() {
            contentInset = UIEdgeInsets(top: max(0, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0)
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != laid, bounds.width > 0, bounds.height > 0, let i = photo.image else { return }
            laid = bounds.size
            zoomScale = 1
            let k = min(bounds.width / i.size.width, bounds.height / i.size.height)
            photo.frame = CGRect(x: 0, y: 0, width: i.size.width * k, height: i.size.height * k)
            contentSize = photo.frame.size
            centre()
            draw()
        }
        func draw() {
            let s = photo.bounds.size
            func path(_ quads: [[CGPoint]]) -> CGPath {
                let p = CGMutablePath()
                for q in quads { p.addLines(between: q.map { CGPoint(x: $0.x * s.width, y: $0.y * s.height) }); p.closeSubpath() }
                return p
            }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            found.path = path(marks); chosen.path = path(picked)
            CATransaction.commit()
        }
        @objc private func tapped(_ g: UITapGestureRecognizer) {
            let p = g.location(in: photo), s = photo.bounds.size
            var best: (Int, CGFloat)?
            for (n, q) in marks.enumerated() {
                let xs = q.map { $0.x * s.width }, ys = q.map { $0.y * s.height }
                let dx = max(xs.min()! - p.x, 0, p.x - xs.max()!), dy = max(ys.min()! - p.y, 0, p.y - ys.max()!)
                // inside several boxes (slanted text): the one whose middle is nearest
                let mid = hypot(p.x - xs.reduce(0, +) / 4, p.y - ys.reduce(0, +) / 4)
                let d = hypot(dx, dy)
                if d <= 16 / zoomScale, d * 1000 + mid < best?.1 ?? .infinity { best = (n, d * 1000 + mid) }
            }
            if let best { onTap?(best.0) }
        }
    }

    func makeUIView(context: Context) -> Canvas {
        let c = Canvas()
        c.photo.image = image
        return c
    }
    func updateUIView(_ c: Canvas, context: Context) {
        c.onTap = onTap
        c.marks = marks; c.picked = picked
        c.draw()
    }
}

/// correcting what was read, with the Japanese keyboard when the phone has one
struct PhotoTextEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    let save: (String) -> Void

    var body: some View {
        NavigationStack {
            LangTextView(text: $text, lang: .ja)
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .padding(16)
                .background(Theme.bg.ignoresSafeArea())
                .navigationTitle(L("改字"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("完成")) { save(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

struct LangTextView: UIViewRepresentable {
    @Binding var text: String
    let lang: Lang

    final class Field: UITextView {
        var lang = Lang.ja
        override var textInputMode: UITextInputMode? { LangUITextField.mode(lang) ?? super.textInputMode }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() } }
        }
    }
    func makeUIView(context: Context) -> Field {
        let f = Field()
        f.lang = lang
        f.delegate = context.coordinator
        f.backgroundColor = .clear
        f.textColor = .white
        f.font = RubyText.jaFont(20)
        f.text = text
        return f
    }
    func updateUIView(_ f: Field, context: Context) { context.coordinator.parent = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: LangTextView
        init(_ p: LangTextView) { parent = p }
        func textViewDidChange(_ v: UITextView) { parent.text = v.text }
    }
}

/// iOS's own camera screen
struct CameraView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let taken: (UIImage) -> Void
    static var here: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) { context.coordinator.parent = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: CameraView
        init(_ p: CameraView) { parent = p }
        func imagePickerController(_ c: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { parent.taken(i) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ c: UIImagePickerController) { parent.dismiss() }
    }
}

/// the camera button of the dictionary's search box: take a photo or pick one
struct PhotoButton: View {
    @Binding var photo: ReadPhoto?
    let speaker: Speaker
    @State private var camera = false
    @State private var library = false
    @State private var item: PhotosPickerItem?
    @State private var taken: UIImage?
    @State private var loading = false
    @State private var denied = false
    @State private var failed = false

    var body: some View {
        Menu {
            if CameraView.here {
                Button(L("影相"), systemImage: "camera") {
                    UIApplication.shared.hideKeyboard(); speaker.stop()
                    if [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) { denied = true } else { camera = true }
                }
            }
            Button(L("揀相"), systemImage: "photo.on.rectangle") { UIApplication.shared.hideKeyboard(); library = true }
        } label: {
            Group { if loading { ProgressView() } else { Image(systemName: "camera.viewfinder").font(.title3) } }
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .foregroundStyle(.white)
        .accessibilityLabel(L("相片認字"))
        .photosPicker(isPresented: $library, selection: $item, matching: .images)
        .onChange(of: item) { _, i in
            guard let i else { return }
            loading = true
            Task {
                let d = try? await i.loadTransferable(type: Data.self)
                loading = false
                item = nil   // so the same photo can be picked again
                if let d, let u = UIImage(data: d) { photo = ReadPhoto(u) } else { failed = true }
            }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: { if let t = taken { taken = nil; photo = ReadPhoto(t) } }) {
            CameraView { taken = $0 }.ignoresSafeArea()
        }
        .alert(L("未有相機權限"), isPresented: $denied) {
            Button(L("開設定")) { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("要喺 iPhone 設定入面俾呢個 App 用相機，先可以影相認字。")) }
        .alert(L("開唔到呢張相。"), isPresented: $failed) { Button(L("好")) {} }
    }
}
