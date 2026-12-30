import AVFoundation
import Speech

/// Recordings of what each person said, one file per line, kept with the conversation.
enum Clips {
    static var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("clips")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }
    static func delete(_ name: String?) { if let name { try? FileManager.default.removeItem(at: url(name)) } }
}

/// Writes the mic sound to an AAC file while the recognizer listens.
final class Recorder {
    private var file: AVAudioFile?
    private let lock = NSLock()
    func open(_ url: URL, format: AVAudioFormat) {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: format.channelCount, AVEncoderBitRateKey: 64000]
        let f = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        lock.lock(); file = f; lock.unlock()
    }
    func write(_ b: AVAudioPCMBuffer) { lock.lock(); try? file?.write(from: b); lock.unlock() }
    func close() { lock.lock(); file = nil; lock.unlock() }
}

/// the recognition requests the mic tap feeds; replaced from the main thread while the tap runs on the audio thread
final class ReqBox {
    private let lock = NSLock()
    private var r: [SFSpeechAudioBufferRecognitionRequest] = []
    var all: [SFSpeechAudioBufferRecognitionRequest] {
        get { lock.lock(); defer { lock.unlock() }; return r }
        set { lock.lock(); r = newValue; lock.unlock() }
    }
}

/// Apple's speech recognizer fed from the mic: the same engine as keyboard dictation.
final class SpeechInput {
    private let engine = AVAudioEngine()
    private let recorder = Recorder()
    private var requests: [SFSpeechAudioBufferRecognitionRequest] = []
    private var tasks: [SFSpeechRecognitionTask] = []
    private var gen = 0
    /// text heard so far, by locale
    private(set) var texts: [String: String] = [:]
    var text: String { texts.values.first ?? "" }
    /// how loud the mic is (0...1), a few times a second, on the main thread
    var onLevel: ((Float) -> Void)?
    /// build 60: also keep the mic sound as 16 kHz PCM for Azure (跟讀練習); set before start
    var capture: PCM16k?

    static func askPermission() async -> String? {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else { return L("冇語音識別權限：去 iPhone 設定 → 日粵翻譯 → 開「語音識別」") }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { return L("冇咪權限：去 iPhone 設定 → 日粵翻譯 → 開「咪高峰」") }
        return nil
    }

    func start(locale: String, raw: Bool = false, continuous: Bool = false, recordTo: URL? = nil, onText: @escaping (String) -> Void, onEnd: @escaping (String?) -> Void) throws {
        try start(locales: [locale], raw: raw, continuous: continuous, recordTo: recordTo, onText: { onText($0[locale] ?? "") }, onEnd: onEnd)
    }

    /// The same mic sound goes to one recognizer per locale (auto language mode uses Japanese and Cantonese together).
    /// onText: the text heard so far, by locale; onEnd: every recognizer stopped by itself (error message or nil)
    /// subtitles: keep other apps' sound playing (a podcast), and recognize on the device when it can (no one-minute limit)
    /// raw: as close as possible to what was actually said, for 學日文 (no punctuation added, no tidying up)
    /// continuous (build 51, 跟讀練習): Apple's recognizer may close its task at the first short pause (after 「それ」 in
    /// 「それは何ですか」); keep what it heard and carry on with a new task on the same mic sound until stop() is called
    func start(locales: [String], subtitles: Bool = false, raw: Bool = false, continuous: Bool = false, recordTo: URL? = nil, onText: @escaping ([String: String]) -> Void, onEnd: @escaping (String?) -> Void) throws {
        stop()
        gen += 1
        let myGen = gen
        texts = [:]
        var recs: [(String, SFSpeechRecognizer)] = []
        for l in locales {
            guard let rec = SFSpeechRecognizer(locale: Locale(identifier: l)) else {
                throw NSError(domain: "jpyue", code: 1, userInfo: [NSLocalizedDescriptionKey: L("部機冇呢種語言嘅語音識別（\(l)）")])
            }
            guard rec.isAvailable else {
                throw NSError(domain: "jpyue", code: 2, userInfo: [NSLocalizedDescriptionKey: L("語音識別暫時用唔到，檢查下網絡")])
            }
            recs.append((l, rec))
        }
        if subtitles { try AudioRoute.configureForListening() } else { try AudioRoute.configure() }

        let makeReq = { () -> SFSpeechAudioBufferRecognitionRequest in
            let r = SFSpeechAudioBufferRecognitionRequest()
            r.shouldReportPartialResults = true
            r.addsPunctuation = !raw
            if subtitles { r.taskHint = .dictation }
            if raw {
                // dictation: words as said, rather than guessing a likely search or command
                r.taskHint = .dictation
                r.contextualStrings = []
            }
            return r
        }
        let box = ReqBox()
        box.all = recs.map { _ in makeReq() }
        requests = box.all

        let fmt = engine.inputNode.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            throw NSError(domain: "jpyue", code: 3, userInfo: [NSLocalizedDescriptionKey: L("收唔到咪嘅聲：可能通緊電話、Siri 或者另一個 app 用緊咪")])
        }
        let node = engine.inputNode
        node.removeTap(onBus: 0)
        if let recordTo { recorder.open(recordTo, format: fmt) }
        let rec = recorder
        let cap = capture
        let level = onLevel
        var n = 0
        node.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in
            box.all.forEach { $0.append(buf) }
            rec.write(buf)
            cap?.append(buf)
            n += 1
            if let level, n % 4 == 0, let ch = buf.floatChannelData?[0] {
                var peak: Float = 0
                for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[i])) }
                DispatchQueue.main.async { level(peak) }
            }
        }
        engine.prepare()
        try engine.start()

        var ended = 0
        var lastErr: String?
        var kept: [String: String] = [:]     // continuous: text of the tasks that already closed
        var restarts = 0
        func run(_ k: Int) {
            let (l, rec) = recs[k]
            let t = rec.recognitionTask(with: box.all[k]) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.gen == myGen else { return }
                    if let r = result {
                        self.texts[l] = SpeechInput.join(kept[l] ?? "", r.bestTranscription.formattedString, locale: l)
                        onText(self.texts)
                    }
                    if error != nil || (result?.isFinal ?? false) {
                        let quiet = (error as NSError?).map { [1110, 216, 301].contains($0.code) } ?? true
                        if continuous, quiet, restarts < 300, self.engine.isRunning {
                            restarts += 1
                            kept[l] = self.texts[l] ?? ""
                            var all = box.all
                            all[k] = makeReq()
                            box.all = all
                            self.requests = all
                            run(k)
                            return
                        }
                        if let e = error as NSError?, ![1110, 216, 301].contains(e.code) { lastErr = "\(e.localizedDescription)（\(e.code)）" }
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
        for k in recs.indices { run(k) }
    }

    /// two pieces of recognized speech: no space between them in Japanese and Chinese
    static func join(_ a: String, _ b: String, locale: String) -> String {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return locale.hasPrefix("ja") || locale.hasPrefix("zh") || locale.hasPrefix("yue") ? a + b : a + " " + b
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
        recorder.close()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }
}

/// Where sound goes. With headphones (wired, AirPods or other Bluetooth) everything plays in the headphones on every
/// page, in high quality (A2DP), while the phone's own mic keeps listening; without them it plays loud on the speaker.
/// Only on the translate page, with the setting 「有耳機都用喇叭讀出」 on, the translation for the other person
/// (Japanese) plays on the phone's speaker so they can hear it. (build 39: before, Bluetooth was only allowed with
/// that setting on, so AirPods were never used, and with it on every Japanese voice went to the speaker.)
enum AudioRoute {
    /// 「有耳機都用喇叭讀出（俾對方聽）」 — translate page only
    static var speakerForOther: Bool { UserDefaults.standard.flag(K.airpods, false) }
    private static var watching: NSObjectProtocol?

    static func configure(speakFor side: Side? = nil, toOther: Bool = false) throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers, .allowBluetoothA2DP])
        try s.setActive(true, options: .notifyOthersOnDeactivation)
        watchRoute()
        useBuiltInMic(s)
        let loud = toOther && side == .jp && speakerForOther && headphonesOn
        try? s.overrideOutputAudioPort(loud ? .speaker : .none)
    }

    /// recognition always uses the phone's mic (AirPods' A2DP has no mic, and the phone hears both people)
    private static func useBuiltInMic(_ s: AVAudioSession) {
        if let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }) { try? s.setPreferredInput(mic) }
    }

    /// headphones plugged in or connected mid-way: stop any speaker override so sound moves to them
    private static func watchRoute() {
        guard watching == nil else { return }
        watching = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { n in
            let r = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if r == .newDeviceAvailable || r == .oldDeviceUnavailable {
                let s = AVAudioSession.sharedInstance()
                try? s.overrideOutputAudioPort(.none)
                useBuiltInMic(s)
            }
        }
    }

    /// subtitle mode: only listen, and let a podcast in another app keep playing
    static func configureForListening() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothA2DP])
        try s.setActive(true)
        watchRoute()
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
    private let slowly = SlowSpeech()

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
    /// slow: at 60% of the speed set in 設定, whatever the voice (see SlowSpeech); `then` is not called
    /// toOther: a translation read out on the translate page for the other person (may go to the speaker, see AudioRoute)
    func speak(_ text: String, side: Side, lang: Lang? = nil, rate: Float? = nil, slow: Bool = false, toOther: Bool = false, then: (() -> Void)? = nil) {
        guard !text.isEmpty else { then?(); return }
        try? AudioRoute.configure(speakFor: side, toOther: toOther)
        stop()
        let v = voice(for: lang ?? side.lang)
        let r = rate ?? Float(UserDefaults.standard.num(K.rate, Double(AVSpeechUtteranceDefaultSpeechRate)))
        if slow {
            slowly.make(text, voice: v, rate: r) { [weak self] url in
                guard let self else { return }
                if let url, let p = try? AVAudioPlayer(contentsOf: url) {
                    p.enableRate = true
                    p.rate = SlowSpeech.speed
                    p.play()
                    self.player = p
                } else {
                    // no sound to slow down: the slowest the voice itself goes
                    let u = AVSpeechUtterance(string: text)
                    u.voice = v
                    u.rate = AVSpeechUtteranceMinimumSpeechRate
                    self.synth.speak(u)
                }
            }
            return
        }
        done = then
        let u = AVSpeechUtterance(string: text)
        u.voice = v
        u.rate = r
        synth.speak(u)
    }

    func stop() { done = nil; slowly.cancel(); synth.stopSpeaking(at: .immediate); player?.stop() }

    private var player: AVAudioPlayer?
    /// play back the recording of what someone said
    func playClip(_ name: String, side: Side) {
        stop()
        try? AudioRoute.configure(speakFor: side)
        player = try? AVAudioPlayer(contentsOf: Clips.url(name))
        player?.volume = 1
        player?.play()
    }
}
