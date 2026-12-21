import AppKit
import SwiftUI
import UserNotifications

@main
struct ClaudeOrqBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject var store = Store.shared

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environmentObject(store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var store: Store

    var body: some View {
        let w = store.waiting.count
        let b = store.busy.count
        HStack(spacing: 3) {
            if w > 0 {
                Image(systemName: "hand.raised.fill")
                Text("\(w)")
            } else if b > 0 {
                Image(systemName: "bolt.fill")
                Text("\(b)")
            } else {
                Image(systemName: "bolt")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Task { @MainActor in await Snapshot.run(to: CommandLine.arguments[i + 1]) }
            return
        }
        if CommandLine.arguments.contains("--notify-test") {
            Task { await Notifier.diagnose(); exit(0) }
            return
        }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            Notifier.requestAuth()
            Task { await Notifier.refreshAuth() }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let id = response.notification.request.content.userInfo["sessionId"] as? String {
            Task { @MainActor in Store.shared.focus(sessionId: id) }
        }
        completionHandler()
    }
}

/// `ClaudeOrqBar --snapshot out.png` renders the popover with live data to PNG and exits (for checking the design).
@MainActor
enum Snapshot {
    static func run(to path: String) async {
        let store = Store.shared
        for _ in 0..<50 where store.lastUpdate == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let first = (store.waiting + store.busy).first?.id
        // demo history for the snapshot only (kept in memory, never saved)
        if store.ended.isEmpty {
            store.ended = store.idle.suffix(3).enumerated().map { i, s in
                EndedSession(session: s, endedAt: Date().addingTimeInterval(Double(-(i + 1) * 2400)), approximate: false)
            }
        }
        let cases: [(String, String?, Filter)] = [("", nil, .all), ("-expanded", first, .all), ("-ended", store.ended.first?.id, .ended)]
        for (suffix, exp, filter) in cases {
            let view = PopoverView(expanded: exp, snapshot: true, filter: filter)
                .environmentObject(store)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: view)
            r.scale = 2
            r.proposedSize = .init(width: popoverWidth, height: nil)
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                let out = suffix.isEmpty ? path : path.replacingOccurrences(of: ".png", with: "\(suffix).png")
                try? png.write(to: URL(fileURLWithPath: out))
            }
        }
        exit(0)
    }
}
