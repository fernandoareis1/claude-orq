import Foundation

/// A session that ended, with the last state we saw before it went away.
struct EndedSession: Codable, Identifiable, Hashable {
    var id: String { session.id }
    let session: Session
    let endedAt: Date
    /// true when the session ended while the app was closed: endedAt is only "before this time".
    let approximate: Bool

    var lived: TimeInterval { endedAt.timeIntervalSince(Date(timeIntervalSince1970: session.startedAt / 1000)) }
}

/// Persists ended sessions plus the last live list, in
/// ~/Library/Application Support/ClaudeOrq/history.json
struct HistoryFile: Codable {
    var ended: [EndedSession] = []
    var lastLive: [Session] = []

    static let limit = 200

    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeOrq", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    static func load() -> HistoryFile {
        guard let data = try? Data(contentsOf: url) else { return HistoryFile() }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(HistoryFile.self, from: data)) ?? HistoryFile()
    }

    func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(self) { try? data.write(to: HistoryFile.url, options: .atomic) }
    }
}

func processAlive(_ pid: Int) -> Bool {
    kill(pid_t(pid), 0) == 0 || errno == EPERM
}
