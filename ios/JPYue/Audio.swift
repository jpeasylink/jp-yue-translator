import AVFoundation
import Speech

/// Apple's speech recognizer fed from the mic: the same engine as keyboard dictation.
final class SpeechInput {
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var gen = 0
    private(set) var text = ""

    static func askPermission() async -> String? {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else { return "冇語音識別權限：去 iPhone 設定 → 日粵翻譯 → 開「語音識別」" }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { return "冇咪權限：去 iPhone 設定 → 日粵翻譯 → 開「咪高峰」" }
        return nil
    }

    /// onText: the text heard so far; onEnd: the recognizer stopped by itself (error message or nil)
    func start(locale: String, onText: @escaping (String) -> Void, onEnd: @escaping (String?) -> Void) throws {
        stop()
        gen += 1
        let myGen = gen
        text = ""
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            throw NSError(domain: "jpyue", code: 1, userInfo: [NSLocalizedDescriptionKey: "部機冇呢種語言嘅語音識別（\(locale)）"])
        }
        guard rec.isAvailable else {
            throw NSError(domain: "jpyue", code: 2, userInfo: [NSLocalizedDescriptionKey: "語音識別暫時用唔到，檢查下網絡"])
        }
        try AudioRoute.configure()

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        request = req

        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf) }
        engine.prepare()
        try engine.start()

        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.gen == myGen else { return }
                if let r = result {
                    self.text = r.bestTranscription.formattedString
                    onText(self.text)
                }
                if error != nil || (result?.isFinal ?? false) {
                    let msg = (error as NSError?).map { e -> String? in
                        // 1110: no speech; 216/301: cancelled
                        if [1110, 216, 301].contains(e.code) { return nil }
                        return e.localizedDescription
                    } ?? nil
                    self.stopEngine()
                    onEnd(msg)
                }
            }
        }
    }

    /// Stops listening and returns what was heard.
    @discardableResult
    func stop() -> String {
        gen += 1
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        stopEngine()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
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

    func voice(for side: Side) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == side.locale }
        return all.first { $0.quality == .premium } ?? all.first { $0.quality == .enhanced } ?? all.first
            ?? AVSpeechSynthesisVoice(language: side.locale)
    }

    /// then: called when it has finished speaking (not when it is stopped)
    func speak(_ text: String, side: Side, then: (() -> Void)? = nil) {
        guard !text.isEmpty else { then?(); return }
        try? AudioRoute.configure(speakFor: side)
        done = nil
        synth.stopSpeaking(at: .immediate)
        done = then
        let u = AVSpeechUtterance(string: text)
        u.voice = voice(for: side)
        synth.speak(u)
    }

    func stop() { done = nil; synth.stopSpeaking(at: .immediate) }
}
