import AVFoundation
import Foundation

// MARK: 跟讀練習 scored by Microsoft Azure pronunciation assessment (build 60)
// The recording is compared sound by sound with the line itself, so a word said wrongly is not "corrected" into the
// right one the way the iPhone's recognizer does. Without a key, or when Azure can't be reached, the old scoring is used.

enum AzureKey {
    /// in the iPhone's Keychain, like the Anthropic key; never in the code
    static var key: String {
        get { Keychain.get("azureSpeech") ?? "" }
        set { Keychain.set("azureSpeech", newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    static var region: String {
        get {
            let r = (UserDefaults.standard.string(forKey: "azureRegion") ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return r.isEmpty ? "japaneast" : r
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), forKey: "azureRegion") }
    }
    static var isSet: Bool { !key.isEmpty }
}

/// The mic sound as 16 kHz mono 16-bit PCM, what Azure's short-audio API takes. Fed from the mic tap (audio thread).
final class PCM16k {
    private let lock = NSLock()
    private var conv: AVAudioConverter?
    private var from: AVAudioFormat?
    private var data = Data()
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    /// Azure takes at most 30 s for pronunciation assessment
    private let maxBytes = 16000 * 2 * 30

    func append(_ buf: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard data.count < maxBytes else { return }
        if conv == nil || from != buf.format {
            from = buf.format
            conv = AVAudioConverter(from: buf.format, to: PCM16k.format)
        }
        guard let conv else { return }
        let cap = AVAudioFrameCount(Double(buf.frameLength) * 16000 / buf.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: PCM16k.format, frameCapacity: cap) else { return }
        var given = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buf
        }
        guard err == nil, out.frameLength > 0, let p = out.int16ChannelData?[0] else { return }
        data.append(Data(bytes: p, count: Int(out.frameLength) * 2))
    }

    /// the sound so far as a WAV file
    var wav: Data { lock.lock(); defer { lock.unlock() }; return AzurePron.wav(pcm: data) }
    var seconds: Double { lock.lock(); defer { lock.unlock() }; return Double(data.count) / 32000 }
}

struct PronWord: Equatable {
    var text: String
    var accuracy: Double
    /// None, Omission, Insertion, Mispronunciation
    var error: String
}

struct PronResult: Equatable {
    var pron: Double
    var accuracy: Double
    var fluency: Double
    var completeness: Double
    var words: [PronWord]
    var heard: String
}

enum AzurePron {
    /// through the server, or with a key of one's own while there is no server
    static var available: Bool { Server.isOn || AzureKey.isSet }
    enum Fail: Error { case noKey, http(Int), net(String), notHeard(String), bad }

    /// a 44-byte RIFF header in front of 16 kHz mono 16-bit samples
    static func wav(pcm: Data, rate: Int = 16000) -> Data {
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(36 + pcm.count); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(pcm.count)
        d.append(pcm)
        return d
    }

    /// the Pronunciation-Assessment header: base64 of the UTF-8 JSON parameters
    static func header(reference: String) -> String {
        let p: [String: String] = ["ReferenceText": reference, "GradingSystem": "HundredMark", "Granularity": "Word",
                                   "Dimension": "Comprehensive", "EnableMiscue": "True"]
        let j = (try? JSONSerialization.data(withJSONObject: p, options: [.sortedKeys])) ?? Data()
        return j.base64EncodedString()
    }

    static func request(wav: Data, reference: String, key: String, region: String) -> URLRequest {
        var u = URLComponents(string: "https://\(region).stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1")!
        u.queryItems = [URLQueryItem(name: "language", value: "ja-JP"), URLQueryItem(name: "format", value: "detailed")]
        var r = URLRequest(url: u.url!)
        r.httpMethod = "POST"
        r.timeoutInterval = 20
        r.setValue(key, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        r.setValue("audio/wav; codecs=audio/pcm; samplerate=16000", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(header(reference: reference), forHTTPHeaderField: "Pronunciation-Assessment")
        r.httpBody = wav
        return r
    }

    static func assess(wav: Data, reference: String) async throws -> PronResult {
        if Server.isOn {
            var r = Server.request("/v1/pronunciation", timeout: 20)
            r.setValue("audio/wav; codecs=audio/pcm; samplerate=16000", forHTTPHeaderField: "content-type")
            r.setValue(header(reference: reference), forHTTPHeaderField: "Pronunciation-Assessment")
            r.httpBody = wav
            return try await Server.withSession(r) { r in
                let (data, resp): (Data, URLResponse)
                do { (data, resp) = try await URLSession.shared.data(for: r) }
                catch { throw Fail.net(error.localizedDescription) }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 else { throw Server.failure(data, status: code) }
                return try parse(data)
            }
        }
        guard AzureKey.isSet else { throw Fail.noKey }
        let req = request(wav: wav, reference: reference, key: AzureKey.key, region: AzureKey.region)
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw Fail.net(error.localizedDescription) }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw Fail.http(code) }
        return try parse(data)
    }

    /// The REST answer puts the scores straight in each NBest entry and word; the SDK's puts them under
    /// "PronunciationAssessment". Both are read. Numbers may come as numbers or strings.
    static func parse(_ data: Data) throws -> PronResult {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Fail.bad }
        let status = "\(o["RecognitionStatus"] ?? "Success")"
        guard status == "Success" || status == "0" else { throw Fail.notHeard(status) }
        guard let best = (o["NBest"] as? [[String: Any]])?.first else { throw Fail.bad }
        func num(_ d: [String: Any], _ k: String) -> Double {
            let pa = d["PronunciationAssessment"] as? [String: Any]
            let v = d[k] ?? pa?[k]
            if let n = v as? NSNumber { return n.doubleValue }
            if let s = v as? String { return Double(s) ?? 0 }
            return 0
        }
        func str(_ d: [String: Any], _ k: String) -> String? {
            (d[k] as? String) ?? ((d["PronunciationAssessment"] as? [String: Any])?[k] as? String)
        }
        let words = (best["Words"] as? [[String: Any]] ?? []).map {
            PronWord(text: ($0["Word"] as? String) ?? "", accuracy: num($0, "AccuracyScore"), error: str($0, "ErrorType") ?? "None")
        }
        return PronResult(pron: num(best, "PronScore"), accuracy: num(best, "AccuracyScore"), fluency: num(best, "FluencyScore"),
                          completeness: num(best, "CompletenessScore"), words: words,
                          heard: (best["Display"] as? String) ?? (o["DisplayText"] as? String) ?? "")
    }

    static func message(_ e: Error) -> String {
        if let s = e as? Server.Failure { return s.localizedDescription }
        switch e as? Fail {
        case .noKey: return ""
        case .http(401): return L("Azure key 或者地區（Region）唔啱（401）")
        case .http(403): return L("Azure 拒絕咗（403）：可能免費額度用完，或者 key 冇權限")
        case .http(429): return L("Azure 太多要求或者免費額度用完（429）")
        case .http(let c): return L("Azure 出錯（\(String(c))）")
        case .net(let m): return L("連唔到 Azure：\(m)")
        case .notHeard: return L("Azure 聽唔到你講嘢")
        default: return L("Azure 回覆睇唔明")
        }
    }
}
