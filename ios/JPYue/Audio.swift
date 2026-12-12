import AVFoundation
import Speech

/// Apple's speech recognizer fed from the mic: the same engine as keyboard dictation.
final class SpeechInput {
    private let engine = AVAudioEngine()
    private var requests: [SFSpeechAudioBufferRecognitionRequest] = []
    private var tasks: [SFSpeechRecognitionTask] = []
    private var gen = 0
    /// text heard so far, by locale
    private(set) var texts: [String: String] = [:]
    var text: String { texts.values.first ?? "" }

    static func askPermission() async -> String? {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else { return "冇語音識別權限：去 iPhone 設定 → 日粵翻譯 → 開「語音識別」" }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { return "冇咪權限：去 iPhone 設定 → 日粵翻譯 → 開「咪高峰」" }
        return nil
    }

    func start(locale: String, onText: @escaping (String) -> Void, onEnd: @escaping (String?) -> Void) throws {
        try start(locales: [locale], onText: { onText($0[locale] ?? "") }, onEnd: onEnd)
    }

    /// The same mic sound goes to one recognizer per locale (auto language mode uses Japanese and Cantonese together).
    /// onText: the text heard so far, by locale; onEnd: every recognizer stopped by itself (error message or nil)
    /// subtitles: keep other apps' sound playing (a podcast), and recognize on the device when it can (no one-minute limit)
    func start(locales: [String], subtitles: Bool = false, onText: @escaping ([String: String]) -> Void, onEnd: @escaping (String?) -> Void) throws {
        stop()
        gen += 1
        let myGen = gen
        texts = [:]
        var recs: [(String, SFSpeechRecognizer)] = []
        for l in locales {
            guard let rec = SFSpeechRecognizer(locale: Locale(identifier: l)) else {
                throw NSError(domain: "jpyue", code: 1, userInfo: [NSLocalizedDescriptionKey: "部機冇呢種語言嘅語音識別（\(l)）"])
            }
            guard rec.isAvailable else {
                throw NSError(domain: "jpyue", code: 2, userInfo: [NSLocalizedDescriptionKey: "語音識別暫時用唔到，檢查下網絡"])
            }
            recs.append((l, rec))
        }
        if subtitles { try AudioRoute.configureForListening() } else { try AudioRoute.configure() }

        let reqs = recs.map { (_, rec) -> SFSpeechAudioBufferRecognitionRequest in
            let r = SFSpeechAudioBufferRecognitionRequest()
            r.shouldReportPartialResults = true
            r.addsPunctuation = true
            if subtitles && rec.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
            if subtitles { r.taskHint = .dictation }
            return r
        }
        requests = reqs

        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in reqs.forEach { $0.append(buf) } }
        engine.prepare()
        try engine.start()

        var ended = 0
        var lastErr: String?
        for (k, (l, rec)) in recs.enumerated() {
            let t = rec.recognitionTask(with: reqs[k]) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.gen == myGen else { return }
                    if let r = result {
                        self.texts[l] = r.bestTranscription.formattedString
                        onText(self.texts)
                    }
                    if error != nil || (result?.isFinal ?? false) {
                        if let e = error as NSError?, ![1110, 216, 301].contains(e.code) { lastErr = e.localizedDescription }
                        ended += 1
                        if ended == recs.count {
                            self.stopEngine()
                            onEnd(lastErr)
                        }
                    }
                }
            }
            tasks.append(t)
        }
    }

    /// Stops listening and returns what was heard (the first locale's text).
    @discardableResult
    func stop() -> String {
        stopAll()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Stops listening and returns what was heard, by locale.
    @discardableResult
    func stopAll() -> [String: String] {
        gen += 1
        requests.forEach { $0.endAudio() }
        tasks.forEach { $0.cancel() }
        tasks = []
        requests = []
        stopEngine()
        return texts.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func stopEngine() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }
}

/// Where sound goes. In AirPods mode the Japanese voice plays on the phone's speaker for the other person,
/// and the Cantonese voice only in the earphones; the phone's own mic keeps listening to both people.
enum AudioRoute {
    static var airpods: Bool { UserDefaults.standard.flag(K.airpods, false) }

    static func configure(speakFor side: Side? = nil) throws {
        let s = AVAudioSession.sharedInstance()
        var opts: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .duckOthers]
        if airpods { opts.insert(.allowBluetoothA2DP) }
        try s.setCategory(.playAndRecord, mode: .default, options: opts)
        try s.setActive(true, options: .notifyOthersOnDeactivation)
        if airpods {
            if let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? s.setPreferredInput(mic) }
            try? s.overrideOutputAudioPort(side == .jp ? .speaker : .none)
        } else {
            try? s.overrideOutputAudioPort(.none)
        }
    }

    /// subtitle mode: only listen, and let a podcast in another app keep playing
    static func configureForListening() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
        try s.setActive(true)
        if let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? s.setPreferredInput(mic) }
    }

    static var headphonesOn: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones].contains($0.portType)
        }
    }
}

/// Reads text aloud through the speaker, also with the silent switch on.
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var done: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let f = done; done = nil
        DispatchQueue.main.async { f?() }
    }

    func voice(for lang: Lang) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == lang.locale }
        return all.first { $0.quality == .premium } ?? all.first { $0.quality == .enhanced } ?? all.first
            ?? AVSpeechSynthesisVoice(language: lang.locale)
    }

    /// side: who it is read to (decides the speaker in AirPods mode); lang: its language (default: that side's)
    /// then: called when it has finished speaking (not when it is stopped)
    func speak(_ text: String, side: Side, lang: Lang? = nil, then: (() -> Void)? = nil) {
        guard !text.isEmpty else { then?(); return }
        try? AudioRoute.configure(speakFor: side)
        done = nil
        synth.stopSpeaking(at: .immediate)
        done = then
        let u = AVSpeechUtterance(string: text)
        u.voice = voice(for: lang ?? side.lang)
        synth.speak(u)
    }

    func stop() { done = nil; synth.stopSpeaking(at: .immediate) }
}
