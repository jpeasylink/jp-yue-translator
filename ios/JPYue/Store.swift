import Foundation

/// Every conversation is kept for good, one JSON file each, until I delete it in 對話記錄 (build 31).
/// Before build 31 they were in UserDefaults, with only the last 60 lines and 200 conversations kept.
/// Files live in Application Support/conversations and go into the iPhone's backups like before.
enum Store {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("conversations")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    /// the conversation on screen now
    static var currentURL: URL { dir.appendingPathComponent("current.json") }
    static func url(_ id: UUID) -> URL { dir.appendingPathComponent("convo-\(id.uuidString).json") }

    private static func write<T: Encodable>(_ v: T, to u: URL) {
        guard let data = try? JSONEncoder().encode(v) else { return }
        try? data.write(to: u, options: .atomic)
    }

    static func saveCurrent(_ msgs: [Msg]) { write(msgs, to: currentURL) }
    static func save(_ c: Convo) { write(c, to: url(c.id)) }
    static func delete(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }

    static func loadCurrent() -> [Msg] {
        guard let data = try? Data(contentsOf: currentURL) else { return [] }
        return (try? JSONDecoder().decode([Msg].self, from: data)) ?? []
    }

    static func loadConvos() -> [Convo] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("convo-") }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Convo.self, from: $0) } }
            .sorted { $0.date > $1.date }
    }

    /// move build 1–30's UserDefaults data into files, once; the old data is removed only after the files read back the same
    static func migrate() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "store31") else { return }
        if let data = d.data(forKey: K.log), let h = try? JSONDecoder().decode([Msg].self, from: data) {
            saveCurrent(h)
            guard loadCurrent().count == h.count else { return }
        }
        if let data = d.data(forKey: K.convos), let cs = try? JSONDecoder().decode([Convo].self, from: data) {
            cs.forEach(save)
            let back = Set(loadConvos().map(\.id))
            guard cs.allSatisfy({ back.contains($0.id) }) else { return }
        }
        d.removeObject(forKey: K.log)
        d.removeObject(forKey: K.convos)
        d.set(true, forKey: "store31")
    }
}

extension Convo {
    /// when the last line was said
    var end: Date { msgs.compactMap(\.at).max() ?? date }
}
