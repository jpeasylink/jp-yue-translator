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
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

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

/// Reads text aloud through the speaker, also with the silent switch on.
final class Speaker: NSObject {
    private let synth = AVSpeechSynthesizer()

    func voice(for side: Side) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == side.locale }
        return all.first { $0.quality == .premium } ?? all.first { $0.quality == .enhanced } ?? all.first
            ?? AVSpeechSynthesisVoice(language: side.locale)
    }

    func speak(_ text: String, side: Side) {
        guard !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
        try? session.setActive(true)
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice(for: side)
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}
