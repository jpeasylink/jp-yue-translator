import CryptoKit
import DeviceCheck
import Foundation

// MARK: the App's own server (Cloudflare, see server/ in the repository)
// It holds the Anthropic and Azure keys, so the App carries none. The phone proves it runs the real App with Apple's
// App Attest, gets a session for a few hours, and sends that with every call.

enum Server {
    /// The server's address. If this were empty, the App would use keys typed in 設定, as before build 66.
    static let url: String = {
        #if DEBUG
        if let u = ProcessInfo.processInfo.environment["SERVER_URL"] { return u }
        #endif
        return "https://jpyue-server.jpyue-server.workers.dev"
    }()
    static var isOn: Bool { !url.isEmpty }
    /// 設定 must be opened first: no server and no key
    static var needsKey: Bool { !isOn && APIKey.value.isEmpty }

    struct Failure: LocalizedError {
        let code: String
        var detail = ""
        var errorDescription: String? {
            switch code {
            case "device_budget": return L("今日嘅 AI 用量已經到上限，聽日再用得返")
            case "total_budget": return L("今日全個 App 嘅 AI 用量已經到上限，聽日再用得返")
            case "device_audio", "total_audio": return L("今日嘅發音評分時間用完，聽日再用得返")
            case "too_fast": return L("用得太快，等一分鐘再試")
            case "region": return L("你而家所在嘅地區用唔到呢個服務")
            case "unsupported": return L("呢部機唔支援 Apple 嘅 App 驗證，用唔到")
            case "apple": return L("Apple 嘅 App 驗證暫時連唔到，等陣再試")
            case "session", "attest", "unknown_device", "full": return L("App 驗證唔成功，等陣再試")
            case "not_ready", "upstream_key": return L("伺服器仲未設定好")
            case "upstream" where !detail.isEmpty: return detail
            default: return L("伺服器出錯（\(code)）")
            }
        }
    }

    static func request(_ path: String, method: String = "POST", timeout: TimeInterval = 30) -> URLRequest {
        var r = URLRequest(url: URL(string: url + path)!)
        r.httpMethod = method
        r.timeoutInterval = timeout
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        return r
    }

    /// what the server says went wrong
    static func failure(_ body: Data, status: Int) -> Failure {
        let e = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        return Failure(code: e?["type"] as? String ?? "HTTP \(status)", detail: e?["message"] as? String ?? "")
    }

    fileprivate static func call(_ r: URLRequest) async throws -> [String: Any] {
        let (data, resp) = try await URLSession.shared.data(for: r)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw failure(data, status: status) }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Runs `body` with a signed-in request; when the server no longer knows the session, signs in again once.
    static func withSession<T>(_ r: URLRequest, _ body: (URLRequest) async throws -> T) async throws -> T {
        for last in [false, true] {
            var r = r
            let t = try await Session.shared.token()
            r.setValue("Bearer " + t, forHTTPHeaderField: "authorization")
            do { return try await body(r) }
            catch let e as Failure where e.code == "session" && !last { await Session.shared.drop(t) }
        }
        throw Failure(code: "session")
    }

    /// sign in ahead of time, so the first translation does not wait for it
    static func warmUp() { if isOn { Task { _ = try? await Session.shared.token() } } }

    struct Usage {
        var hkd = 0.0, hkdLimit = 0.0, pronMin = 0.0, pronMinLimit = 0.0, device = ""
        /// the whole App, only for the owner's phone
        var total: (hkd: Double, limit: Double, month: Double)?
    }
    static func usage() async throws -> Usage {
        let o = try await withSession(request("/v1/usage", method: "GET")) { try await call($0) }
        func n(_ d: [String: Any], _ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
        var u = Usage(hkd: n(o, "hkd"), hkdLimit: n(o, "hkdLimit"), pronMin: n(o, "pronMin"), pronMinLimit: n(o, "pronMinLimit"), device: o["device"] as? String ?? "")
        if let t = o["total"] as? [String: Any] { u.total = (n(t, "hkd"), n(t, "hkdLimit"), n(t, "monthHkd")) }
        return u
    }

    /// one sign-in at a time, shared by every call that needs it
    actor Session {
        static let shared = Session()
        private var current: (token: String, until: Date)?
        private var running: Task<String, Error>?

        func drop(_ t: String) { if current?.token == t { current = nil } }

        func token() async throws -> String {
            if let c = current, c.until > Date().addingTimeInterval(300) { return c.token }
            if let r = running { return try await r.value }
            let t = Task { try await signIn() }
            running = t
            defer { running = nil }
            return try await t.value
        }

        private func open(_ path: String, _ body: [String: String]) async throws -> String {
            var r = Server.request(path)
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            let o = try await Server.call(r)
            guard let t = o["token"] as? String, let ms = (o["expires"] as? NSNumber)?.doubleValue else { throw Failure(code: "bad reply") }
            current = (t, Date(timeIntervalSince1970: ms / 1000))
            return t
        }
        private func challenge() async throws -> String {
            guard let c = try await Server.call(Server.request("/v1/challenge", method: "GET"))["challenge"] as? String else { throw Failure(code: "bad reply") }
            return c
        }
        private func hash(_ s: String) -> Data { Data(SHA256.hash(data: Data(s.utf8))) }

        private func signIn() async throws -> String {
            #if DEBUG
            // the simulator has no App Attest: a server on this Mac takes this word instead (server/.dev.vars)
            if let d = ProcessInfo.processInfo.environment["SERVER_DEV_TOKEN"] { return try await open("/v1/session", ["dev": d]) }
            #endif
            let apple = DCAppAttestService.shared
            guard apple.isSupported else { throw Failure(code: "unsupported") }
            // a phone the server already knows; the key is gone after a reinstall, then it starts again below
            if let id = Keychain.get("attestKey"), !id.isEmpty {
                let c = try await challenge()
                do {
                    let a = try await apple.generateAssertion(id, clientDataHash: hash(c))
                    return try await open("/v1/session", ["keyId": id, "assertion": a.base64EncodedString(), "challenge": c])
                } catch let e as Failure where e.code != "attest" && e.code != "unknown_device" { throw e }
                catch let e as URLError { throw e }
                catch let e as DCError where e.code == .serverUnavailable { throw Failure(code: "apple") }
                catch { Keychain.set("attestKey", "") }
            }
            let id: String
            if let p = Keychain.get("attestPending"), !p.isEmpty { id = p }
            else { do { id = try await apple.generateKey() } catch { throw Failure(code: "apple") } }
            let c = try await challenge()
            let att: Data
            do { att = try await apple.attestKey(id, clientDataHash: hash(c)) }
            catch let e as DCError where e.code == .serverUnavailable {
                Keychain.set("attestPending", id) // Apple asks to try the same key again later
                throw Failure(code: "apple")
            } catch { Keychain.set("attestPending", ""); throw Failure(code: "attest") }
            Keychain.set("attestPending", "")
            let t = try await open("/v1/attest", ["keyId": id, "attestation": att.base64EncodedString(), "challenge": c])
            Keychain.set("attestKey", id)
            return t
        }
    }
}
