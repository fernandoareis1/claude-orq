import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

enum Shell {
    static let cmux = "/Applications/cmux.app/Contents/Resources/bin/cmux"

    static var orq: String? {
        let candidates = [
            NSHomeDirectory() + "/.local/bin/claude-orq",
            "/opt/homebrew/bin/claude-orq",
            "/usr/local/bin/claude-orq",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["CMUX_QUIET"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (false, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var sessions: [Session] = []
    @Published var ended: [EndedSession] = []
    // not @Published: the header reads it on its own 1s timer, so a refresh
    // with unchanged data does not redraw the whole popover
    var lastUpdate: Date?
    @Published var error: String?
    @Published var toast: (text: String, ok: Bool)?
    /// macOS denied this app's notifications (they fall back to cmux).
    @Published var notifyBlocked = false

    @AppStorage("notify") var notify = true

    /// Faster refresh while the popover is open.
    var popoverOpen = false {
        didSet {
            if popoverOpen {
                refresh()
                Task { await Notifier.refreshAuth() }
            }
        }
    }

    private var previous: [String: Kind] = [:]
    private var history = HistoryFile.load()
    private var loading = false
    private var tick = 0

    private init() {
        ended = history.ended
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.onTick() }
        }
    }

    private func onTick() {
        tick += 1
        if popoverOpen || tick % 4 == 0 { refresh() }
    }

    var waiting: [Session] { sessions.filter { $0.kind == .waiting } }
    var busy: [Session] { sessions.filter { $0.kind == .busy } }
    var idle: [Session] { sessions.filter { !$0.isActive }.sorted { $0.statusSince > $1.statusSince } }

    func refresh() {
        guard !loading else { return }
        guard let bin = Shell.orq else {
            error = "claude-orq não encontrado em ~/.local/bin. Rode `bun run install-bin` no projeto."
            return
        }
        loading = true
        Task.detached(priority: .utility) {
            let r = Shell.run(bin, ["--json"])
            let decoded = try? JSONDecoder().decode([Session].self, from: Data(r.out.utf8))
            await MainActor.run {
                self.loading = false
                guard let list = decoded else {
                    self.error = "Não consegui ler as sessões (claude-orq --json falhou)."
                    return
                }
                self.error = nil
                self.apply(list)
            }
        }
    }

    private func apply(_ list: [Session]) {
        let firstLoad = lastUpdate == nil
        if notify && !firstLoad {
            for s in list {
                guard let before = previous[s.id], before != s.kind else { continue }
                if s.kind == .waiting {
                    Notifier.post(title: "\(s.displayName) precisa de você", body: s.workspaceName.map { "Workspace \($0)" } ?? "", session: s)
                } else if before == .busy && s.kind == .idle {
                    Notifier.post(title: "✓ \(s.displayName) terminou", body: s.lastPrompt ?? "", session: s)
                }
            }
        }
        previous = Dictionary(list.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
        trackEnded(list, firstLoad: firstLoad)
        if list != sessions { sessions = list }
        lastUpdate = Date()
    }

    // MARK: history of ended sessions

    /// A session counts as ended only when it left the list AND its process is gone,
    /// so a transient read glitch never moves a live session to the history.
    private func trackEnded(_ list: [Session], firstLoad: Bool) {
        let live = Set(list.map(\.id))
        // On launch, compare with the list saved at the last run: those ended while the app was closed.
        let before = firstLoad ? history.lastLive : sessions
        var changed = false
        for s in before where !live.contains(s.id) && !processAlive(s.pid) {
            history.ended.removeAll { $0.id == s.id }
            history.ended.insert(EndedSession(session: s, endedAt: Date(), approximate: firstLoad), at: 0)
            changed = true
        }
        // A resumed session (same id) is live again: take it out of the history.
        let n = history.ended.count
        history.ended.removeAll { live.contains($0.id) }
        changed = changed || history.ended.count != n
        if history.ended.count > HistoryFile.limit { history.ended.removeLast(history.ended.count - HistoryFile.limit) }

        let liveChanged = Set(history.lastLive.map(\.id)) != live
        history.lastLive = list
        if changed { ended = history.ended }
        if changed || liveChanged || tick % 30 == 0 { history.save() }
    }

    func removeEnded(_ e: EndedSession) {
        history.ended.removeAll { $0.id == e.id }
        ended = history.ended
        history.save()
    }

    func clearEnded() {
        history.ended.removeAll()
        ended = []
        history.save()
    }

    /// Opens a new cmux workspace in the session's folder running `claude --resume <id>`.
    func resume(_ e: EndedSession) {
        let s = e.session
        Task.detached {
            var args = ["new-workspace", "--name", s.displayName, "--command", "claude --resume \(s.sessionId)", "--focus", "true"]
            if !s.cwd.isEmpty { args += ["--cwd", s.cwd] }
            let r = Shell.run(Shell.cmux, args)
            await MainActor.run {
                self.show(r.ok ? "Retomando \(s.displayName) num workspace novo" : "O cmux não conseguiu abrir o workspace", ok: r.ok)
                if r.ok {
                    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/cmux.app"), configuration: .init())
                }
            }
        }
    }

    // MARK: actions

    func focus(_ s: Session) {
        guard let ws = s.workspaceId else {
            show("Essa sessão não está num workspace do cmux", ok: false)
            return
        }
        Task.detached {
            Shell.run(Shell.cmux, ["select-workspace", "--workspace", ws])
            if let surf = s.surfaceId { Shell.run(Shell.cmux, ["focus-panel", "--panel", surf, "--workspace", ws]) }
        }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/cmux.app"), configuration: .init())
    }

    func focus(sessionId: String) {
        if let s = sessions.first(where: { $0.id == sessionId }) { focus(s) }
    }

    func send(_ s: Session, _ text: String) {
        guard let target = s.surfaceId ?? s.workspaceId else {
            show("Essa sessão não está num workspace do cmux", ok: false)
            return
        }
        Task.detached {
            let r = Shell.run(Shell.cmux, ["agent", "message", target, "--from", "claude-orq", "--", text])
            await MainActor.run {
                self.show(r.ok ? "Mensagem enviada para \(s.displayName)" : "O cmux recusou a mensagem", ok: r.ok)
            }
        }
    }

    func screen(_ s: Session) async -> String {
        guard let surf = s.surfaceId else { return "Sessão fora do cmux." }
        return await Task.detached {
            Shell.run(Shell.cmux, ["read-screen", "--surface", surf, "--lines", "60"]).out
        }.value
    }

    /// Ends the Claude Code process of a session: SIGTERM, then SIGKILL after 5s.
    /// Checks first that the pid still belongs to `claude` (pids get reused).
    /// The transcript stays on disk, so the session can be resumed with `claude --resume <id>`.
    func terminate(_ s: Session, closeTab: Bool) {
        let pid = pid_t(s.pid)
        Task.detached {
            let comm = Shell.run("/bin/ps", ["-p", "\(pid)", "-o", "comm="]).out
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard (comm as NSString).lastPathComponent.hasPrefix("claude") else {
                await MainActor.run { self.show("Esse processo já não é o Claude; nada foi encerrado", ok: false) }
                return
            }
            kill(pid, SIGTERM)
            var alive = true
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(250))
                if kill(pid, 0) != 0 { alive = false; break }
            }
            if alive {
                kill(pid, SIGKILL)
                try? await Task.sleep(for: .milliseconds(300))
                alive = kill(pid, 0) == 0
            }
            if !alive, closeTab, let surf = s.surfaceId {
                var args = ["close-surface", "--surface", surf, "--force"]
                if let ws = s.workspaceId { args += ["--workspace", ws] }
                Shell.run(Shell.cmux, args)
            }
            let ended = !alive
            await MainActor.run {
                self.show(!ended ? "Não consegui encerrar \(s.displayName)" : "Sessão \(s.displayName) encerrada", ok: ended)
                self.refresh()
            }
        }
    }

    func testNotification() {
        let target = sessions.first { $0.surfaceId != nil } ?? sessions.first
        guard let s = target else { show("Nenhuma sessão aberta para testar", ok: false); return }
        Notifier.post(title: "✓ Teste do Claude Orq", body: "É assim que você será avisado quando um agente terminar.", session: s)
        show(Notifier.authorized ? "Notificação de teste enviada" : "Teste enviado pelo cmux (app sem permissão no macOS)", ok: true)
    }

    func show(_ text: String, ok: Bool) {
        withAnimation { toast = (text, ok) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation { if self.toast?.text == text { self.toast = nil } }
        }
    }

    // MARK: launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                show("Não foi possível alterar o início automático", ok: false)
            }
            objectWillChange.send()
        }
    }
}

enum Notifier {
    /// `ClaudeOrqBar --notify-test`: prints the permission state and posts a test notification.
    static func diagnose() async {
        let c = UNUserNotificationCenter.current()
        print("bundle:", Bundle.main.bundleIdentifier ?? "nenhum")
        let granted = (try? await c.requestAuthorization(options: [.alert, .sound])) ?? false
        let st = await c.notificationSettings()
        print("granted:", granted, "status:", st.authorizationStatus.rawValue, "alert:", st.alertSetting.rawValue, "style:", st.alertStyle.rawValue)
        let content = UNMutableNotificationContent()
        content.title = "Claude Orq"
        content.body = "Notificação de teste"
        do {
            try await c.add(UNNotificationRequest(identifier: "test-\(Date().timeIntervalSince1970)", content: content, trigger: nil))
            print("posted: ok")
        } catch { print("posted: erro", error) }
        try? await Task.sleep(for: .seconds(1))
    }

    /// Whether macOS lets this app post banners. When it does not, notifications go through cmux.
    @MainActor static var authorized = false

    static func requestAuth() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            Task { await refreshAuth() }
        }
    }

    static func refreshAuth() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let st = await UNUserNotificationCenter.current().notificationSettings()
        let ok = st.authorizationStatus == .authorized || st.authorizationStatus == .provisional
        await MainActor.run {
            authorized = ok
            Store.shared.notifyBlocked = !ok
        }
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=local.claude-orq.menubar")!

    @MainActor
    static func post(title: String, body: String, session: Session) {
        if authorized {
            postNative(title: title, body: body, session: session)
        } else if let surf = session.surfaceId {
            // Fallback: cmux posts the banner for the session's own tab (and rings the pane).
            let args = ["notify", "--surface", surf, "--title", title, "--body", String(body.prefix(180))]
            Task.detached { Shell.run(Shell.cmux, args) }
        }
    }

    static func postNative(title: String, body: String, session: Session) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = String(body.prefix(180))
        c.sound = .default
        c.userInfo = ["sessionId": session.id]
        let req = UNNotificationRequest(identifier: "\(session.id)-\(Date().timeIntervalSince1970)", content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
