import SwiftUI

/// One Claude Code session, as printed by `claude-orq --json`.
struct Session: Codable, Identifiable, Hashable {
    var id: String { sessionId }
    let pid: Int
    let sessionId: String
    /// cmux tab name when meaningful, else Claude's name (optional: older history entries lack it)
    let title: String?
    let name: String
    let cwd: String
    let status: String
    let statusSince: Double
    let startedAt: Double
    let workspaceId: String?
    let workspaceName: String?
    let surfaceId: String?
    let surfaceName: String?
    let transcriptPath: String?
    let model: String?
    let contextTokens: Double?
    let contextMax: Double?
    let lastPrompt: String?
    let currentTool: String?
    let currentToolDetail: String?
    let currentToolSince: Double?
    let pendingTool: Bool

    var displayName: String { title ?? name }

    var kind: Kind { Kind(rawValue: status) ?? .other }

    var since: Date { Date(timeIntervalSince1970: statusSince / 1000) }

    var contextPercent: Double? {
        guard let t = contextTokens, let m = contextMax, m > 0 else { return nil }
        return t / m * 100
    }

    var shortModel: String {
        guard let m = model else { return "—" }
        return m.replacingOccurrences(of: "claude-", with: "")
    }

    var isActive: Bool { kind == .busy || kind == .waiting }

    /// What to show under the name: the running tool while active, else the last prompt.
    var activity: String? {
        if isActive, pendingTool, let tool = currentTool {
            if let d = currentToolDetail, !d.isEmpty { return "\(tool) · \(d)" }
            return tool
        }
        return lastPrompt
    }

    var shortCwd: String {
        let home = NSHomeDirectory()
        return cwd.hasPrefix(home) ? "~" + cwd.dropFirst(home.count) : cwd
    }
}

enum Kind: String {
    case waiting, busy, idle, shell, dead, unknown
    case other
    /// only for the history tab
    case ended

    var color: Color {
        switch self {
        case .waiting: return .orange
        case .busy: return .green
        case .shell: return .blue
        case .dead: return .red
        case .ended: return .purple
        default: return .secondary
        }
    }

    var label: String {
        switch self {
        case .waiting: return "Precisa de você"
        case .busy: return "Trabalhando"
        case .idle: return "Ociosa"
        case .shell: return "Shell"
        case .dead, .ended: return "Encerrada"
        default: return "—"
        }
    }
}

enum Fmt {
    static func tokens(_ n: Double?) -> String {
        guard let n else { return "—" }
        if n >= 1_000_000 {
            let v = n / 1_000_000
            return v == v.rounded() ? "\(Int(v))M" : String(format: "%.1fM", v)
        }
        if n >= 1000 { return "\(Int((n / 1000).rounded()))k" }
        return "\(Int(n))"
    }

    /// 0:42 · 12:05 · 1:02:33 — for running timers.
    static func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// 45s · 12min · 3h · 2d — for "how long ago".
    static func ago(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)min" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }

    static func contextColor(_ p: Double) -> Color {
        p >= 80 ? .red : p >= 50 ? .orange : .green
    }
}
