import AppKit
import SwiftUI

enum Filter: Equatable { case all, waiting, busy, idle, ended }

let popoverWidth: CGFloat = 500

struct PopoverView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var expanded: String?
    @State private var showAllIdle = false

    private let snapshot: Bool
    init(expanded: String? = nil, snapshot: Bool = false, filter: Filter = .all) {
        _expanded = State(initialValue: expanded)
        _filter = State(initialValue: filter)
        self.snapshot = snapshot
    }

    private func matches(_ s: Session) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return [s.displayName, s.name, s.workspaceName ?? "", s.lastPrompt ?? "", s.shortCwd]
            .contains { $0.localizedCaseInsensitiveContains(q) }
    }

    private var endedItems: [EndedSession] {
        store.ended.filter { matches($0.session) }
    }

    private var sections: [(title: String, kind: Kind, items: [Session], total: Int)] {
        var out: [(String, Kind, [Session], Int)] = []
        if filter == .ended { return out }
        let w = store.waiting.filter(matches)
        let b = store.busy.filter(matches)
        let i = store.idle.filter(matches)
        if (filter == .all || filter == .waiting) && !w.isEmpty { out.append(("Precisa de você", .waiting, w, w.count)) }
        if (filter == .all || filter == .busy) && !b.isEmpty { out.append(("Trabalhando", .busy, b, b.count)) }
        if (filter == .all || filter == .idle) && !i.isEmpty {
            let limit = (showAllIdle || filter == .idle || !query.isEmpty) ? i.count : 5
            out.append(("Ociosas", .idle, Array(i.prefix(limit)), i.count))
        }
        return out
    }

    private var listHeight: CGFloat {
        let rows = filter == .ended ? endedItems.count : sections.reduce(0) { $0 + $1.items.count }
        let secs = filter == .ended ? 1 : sections.count
        let extra: CGFloat = expanded != nil ? 230 : 0
        let h = CGFloat(rows) * 70 + CGFloat(secs) * 30 + 20 + extra
        return min(max(h, 140), 520)
    }

    @ViewBuilder private var listContent: some View {
        if filter == .ended {
            HStack {
                SectionHeader(title: "Encerradas", count: endedItems.count, color: Kind.ended.color)
                if !store.ended.isEmpty {
                    Button("Limpar histórico") { withAnimation(.snappy) { store.clearEnded() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                }
            }
            .padding(.top, 6)
            ForEach(endedItems) { e in
                EndedCard(item: e, expanded: expanded == e.id) {
                    withAnimation(.snappy(duration: 0.25)) {
                        expanded = expanded == e.id ? nil : e.id
                    }
                }
            }
        } else {
                        ForEach(sections, id: \.title) { sec in
                            SectionHeader(title: sec.title, count: sec.total, color: sec.kind.color)
                                .padding(.top, 6)
                            ForEach(sec.items) { s in
                                SessionCard(session: s, expanded: expanded == s.id) {
                                    withAnimation(.snappy(duration: 0.25)) {
                                        expanded = expanded == s.id ? nil : s.id
                                    }
                                }
                                // new identity when the status changes: the card was keeping
                                // the busy look (green dot, running clock) after going idle
                                .id("\(s.id)|\(s.status)|\(s.statusSince)")
                            }
                            if sec.kind == .idle, sec.total > sec.items.count {
                                Button {
                                    withAnimation(.snappy) { showAllIdle = true }
                                } label: {
                                    Text("Mostrar todas (\(sec.total))")
                                        .font(.caption.weight(.medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                        }
        }
    }

    private var isEmpty: Bool { filter == .ended ? endedItems.isEmpty : sections.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
            SummaryChips(filter: $filter)
                .padding(.horizontal, 14)
                .padding(.top, 10)
            SearchField(text: $query)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            Divider().opacity(0.5)

            if let err = store.error {
                Banner(text: err, color: .red).padding(12)
            }
            if store.notify && store.notifyBlocked {
                NotifyBlockedBanner()
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }

            if isEmpty {
                EmptyState(searching: !query.isEmpty, ended: filter == .ended).frame(height: 160)
            } else {
                if snapshot {
                    VStack(alignment: .leading, spacing: 6) { listContent }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) { listContent }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 10)
                    }
                    .frame(height: listHeight)
                    .scrollIndicators(.never)
                }
            }
        }
        .frame(width: popoverWidth)
        .overlay(alignment: .bottom) {
            if let t = store.toast {
                Toast(text: t.text, ok: t.ok)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear { store.popoverOpen = true }
        .onDisappear {
            store.popoverOpen = false
            showAllIdle = false
        }
    }
}

// MARK: - Header

struct HeaderView: View {
    @EnvironmentObject var store: Store
    @AppStorage("notify") private var notify = true

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.75, green: 0.35, blue: 0.25)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text("Sessões do Claude").font(.system(size: 14, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(subtitle(now: ctx.date)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                store.refresh()
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(IconButtonStyle())
            .help("Atualizar")

            Menu {
                Toggle("Notificar quando terminar ou pedir permissão", isOn: $notify)
                Button("Enviar notificação de teste") { store.testNotification() }
                Toggle("Abrir ao iniciar o Mac", isOn: Binding(get: { store.launchAtLogin }, set: { store.launchAtLogin = $0 }))
                Divider()
                Button("Sair do Claude Orq") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .buttonStyle(IconButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
    }

    private func subtitle(now: Date) -> String {
        let n = store.sessions.count
        let base = "\(n) \(n == 1 ? "sessão aberta" : "sessões abertas")"
        guard let t = store.lastUpdate else { return base }
        let s = Int(now.timeIntervalSince(t))
        return base + (s < 3 ? " · ao vivo" : " · atualizado há \(Fmt.ago(Double(s)))")
    }
}

struct IconButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 26, height: 26)
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.15 : hover ? 0.08 : 0)))
            .contentShape(Circle())
            .onHover { hover = $0 }
    }
}

// MARK: - Chips & search

struct SummaryChips: View {
    @EnvironmentObject var store: Store
    @Binding var filter: Filter

    var body: some View {
        HStack(spacing: 6) {
            chip("Aguardando", store.waiting.count, .orange, .waiting)
            chip("Trabalhando", store.busy.count, .green, .busy)
            chip("Ociosas", store.idle.count, .gray, .idle)
            chip("Encerradas", store.ended.count, Kind.ended.color, .ended)
            Spacer(minLength: 0)
        }
    }

    private func chip(_ label: String, _ n: Int, _ color: Color, _ f: Filter) -> some View {
        let selected = filter == f
        return Button {
            withAnimation(.snappy(duration: 0.2)) { filter = selected ? .all : f }
        } label: {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).foregroundStyle(selected ? .primary : .secondary)
                Text("\(n)").fontWeight(.semibold).monospacedDigit()
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(selected ? color.opacity(0.22) : Color.primary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(selected ? color.opacity(0.5) : .clear, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(n == 0 && !selected ? 0.55 : 1)
    }
}

struct SearchField: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
            TextField("Buscar sessão, workspace ou pedido", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

struct SectionHeader: View {
    let title: String
    let count: Int
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(color.opacity(0.15)))
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Session card

struct SessionCard: View {
    @EnvironmentObject var store: Store
    let session: Session
    let expanded: Bool
    let onTap: () -> Void
    @State private var hover = false

    var body: some View {
        let s = session
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                StatusDot(kind: s.kind)
                    .frame(width: 14)

                VStack(alignment: .leading, spacing: 3) {
                    Text(s.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: s.workspaceName == nil ? "terminal" : "rectangle.split.2x1")
                            .font(.system(size: 9.5))
                        Text(s.workspaceName ?? "fora do cmux")
                            .lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    if let a = s.activity, !expanded {
                        Text(a)
                            .font(.system(size: 11))
                            .foregroundStyle(s.isActive ? .secondary : .tertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                if hover && !expanded && s.workspaceId != nil {
                    Button { store.focus(s) } label: {
                        Image(systemName: "arrow.up.forward").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(IconButtonStyle())
                    .help("Ir para o workspace")
                    .transition(.opacity)
                }

                Elapsed(session: s)
                    .frame(minWidth: 44, alignment: .trailing)

                ContextRing(percent: s.contextPercent)
                    .help("Contexto: \(Fmt.tokens(s.contextTokens)) de \(Fmt.tokens(s.contextMax)) tokens")
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if expanded {
                SessionDetail(session: s)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(expanded ? 0.08 : hover ? 0.065 : 0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(s.kind == .waiting ? Color.orange.opacity(0.55) : Color.primary.opacity(expanded ? 0.08 : 0), lineWidth: 1)
        )
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

struct StatusDot: View {
    let kind: Kind

    private var pulses: Bool { kind == .busy || kind == .waiting }

    var body: some View {
        ZStack {
            if pulses {
                // Pulse runs in Core Animation: SwiftUI never re-renders for it.
                // (A TimelineView redrawing the card 30x/s swallowed clicks on busy cards.)
                PulseRing(color: NSColor(kind.color))
                    .frame(width: 14, height: 14)
                    .allowsHitTesting(false)
            }
            Circle()
                .fill(kind == .idle ? Color.secondary.opacity(0.45) : kind.color)
                .frame(width: 9, height: 9)
        }
        .frame(width: 14, height: 14)
        .help(kind.label)
    }
}

struct PulseRing: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> NSView {
        let v = PassThroughView()
        v.wantsLayer = true
        let ring = CALayer()
        ring.name = "pulse"
        v.layer?.addSublayer(ring)
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        guard let ring = v.layer?.sublayers?.first(where: { $0.name == "pulse" }) else { return }
        ring.frame = CGRect(x: 2.5, y: 2.5, width: 9, height: 9)
        ring.cornerRadius = 4.5
        ring.backgroundColor = color.withAlphaComponent(0.45).cgColor
        if ring.animation(forKey: "pulse") == nil {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1; scale.toValue = 2.3
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1; fade.toValue = 0
            let g = CAAnimationGroup()
            g.animations = [scale, fade]
            g.duration = 1.6
            g.repeatCount = .infinity
            g.isRemovedOnCompletion = false
            ring.add(g, forKey: "pulse")
        }
    }

    final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

struct Elapsed: View {
    let session: Session
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let t = ctx.date.timeIntervalSince(session.since)
            if session.isActive {
                Text(Fmt.clock(t))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(session.kind.color)
            } else {
                Text(Fmt.ago(t))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct ContextRing: View {
    let percent: Double?
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 3)
            if let p = percent {
                Circle()
                    .trim(from: 0, to: min(1, p / 100))
                    .stroke(Fmt.contextColor(p), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(p.rounded()))")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("–").font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        }
        .frame(width: 28, height: 28)
    }
}

// MARK: - Detail

struct SessionDetail: View {
    @EnvironmentObject var store: Store
    let session: Session
    @State private var composing = false
    @State private var draft = ""
    @State private var screen: String?
    @State private var confirmingEnd = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let s = session
        VStack(alignment: .leading, spacing: 10) {
            Divider().opacity(0.6)

            if s.isActive, s.pendingTool, let tool = s.currentTool {
                InfoBlock(icon: "hammer.fill", title: "Executando agora") {
                    Text(s.currentToolDetail.map { "\(tool) · \($0)" } ?? tool)
                        .font(.system(size: 11.5))
                        .lineLimit(3)
                }
            }

            if let p = s.lastPrompt {
                InfoBlock(icon: "text.quote", title: "Último pedido") {
                    Text(p)
                        .font(.system(size: 11.5))
                        .lineLimit(5)
                        .textSelection(.enabled)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label("Contexto", systemImage: "brain")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Fmt.tokens(s.contextTokens)) de \(Fmt.tokens(s.contextMax)) tokens")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                GeometryReader { g in
                    let p = (s.contextPercent ?? 0) / 100
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(Fmt.contextColor(s.contextPercent ?? 0).gradient)
                            .frame(width: max(4, g.size.width * min(1, p)))
                    }
                }
                .frame(height: 6)
            }

            HStack(spacing: 6) {
                Tag(icon: "cpu", text: s.shortModel)
                if s.displayName != s.name { Tag(icon: "sparkles", text: s.name).help("Nome da sessão no Claude") }
                Tag(icon: "folder", text: s.shortCwd)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button { store.focus(s) } label: {
                    Label("Ir ao workspace", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.80, green: 0.42, blue: 0.30))
                .disabled(s.workspaceId == nil)

                Button {
                    withAnimation(.snappy) { composing.toggle() }
                    fieldFocused = composing
                } label: {
                    Label("Mensagem", systemImage: "text.bubble")
                }
                .disabled(s.surfaceId == nil && s.workspaceId == nil)

                Button {
                    if screen == nil {
                        Task { let t = await store.screen(s); withAnimation(.snappy) { screen = t } }
                    } else {
                        withAnimation(.snappy) { screen = nil }
                    }
                } label: {
                    Label(screen == nil ? "Ver tela" : "Ocultar tela", systemImage: "terminal")
                }
                .disabled(s.surfaceId == nil)

                Spacer(minLength: 0)

                Button(role: .destructive) {
                    withAnimation(.snappy) { confirmingEnd.toggle() }
                } label: {
                    Image(systemName: "power")
                        .foregroundStyle(.red)
                }
                .help("Encerrar sessão")
            }
            .controlSize(.small)

            if composing {
                HStack(spacing: 6) {
                    TextField("Escreva para \(s.displayName)…", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .lineLimit(1...4)
                        .focused($fieldFocused)
                        .onSubmit(send)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 22))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(draft.isEmpty ? Color.secondary : Color(red: 0.80, green: 0.42, blue: 0.30))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("Entregue pelo cmux: se a sessão estiver ociosa, ela acorda para ler.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }

            if let scr = screen {
                ScrollView {
                    Text(scr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(tela vazia)" : scr)
                        .font(.system(size: 9.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .defaultScrollAnchor(.bottom)
                .frame(height: 170)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))
            }

            if confirmingEnd {
                EndConfirm(session: s) { closeTab in
                    store.terminate(s, closeTab: closeTab)
                    withAnimation(.snappy) { confirmingEnd = false }
                } onCancel: {
                    withAnimation(.snappy) { confirmingEnd = false }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.send(session, text)
        draft = ""
        withAnimation(.snappy) { composing = false }
    }
}

struct InfoBlock<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}

struct Tag: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9))
            Text(text).lineLimit(1).truncationMode(.middle)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - Misc

struct EmptyState: View {
    let searching: Bool
    var ended = false
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: searching ? "magnifyingglass" : ended ? "archivebox" : "moon.zzz")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(searching ? "Nada encontrado" : ended ? "Nenhuma sessão encerrada ainda" : "Nenhuma sessão por aqui")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct Banner: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color)
            Text(text).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.12)))
    }
}

struct Toast: View {
    let text: String
    let ok: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? .green : .red)
            Text(text).font(.system(size: 11.5, weight: .medium)).lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
    }
}

struct EndConfirm: View {
    let session: Session
    let onConfirm: (_ closeTab: Bool) -> Void
    let onCancel: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Encerrar “\(session.displayName)”?", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.red)
            if session.isActive {
                Text("Ela está trabalhando agora: a tarefa em andamento será interrompida.")
                    .font(.system(size: 11))
            }
            HStack(spacing: 4) {
                Text("O histórico fica salvo. Para retomar:")
                Button(copied ? "copiado ✓" : "claude --resume") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("claude --resume \(session.sessionId)", forType: .string)
                    copied = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .help("Copiar o comando para retomar esta sessão")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Cancelar", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if session.surfaceId != nil {
                    Button("Encerrar e fechar a aba") { onConfirm(true) }
                }
                Button("Encerrar") { onConfirm(false) }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.red.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.red.opacity(0.3), lineWidth: 1))
    }
}

// MARK: - Ended sessions

struct EndedCard: View {
    @EnvironmentObject var store: Store
    let item: EndedSession
    let expanded: Bool
    let onTap: () -> Void
    @State private var hover = false
    @State private var copied = false

    var body: some View {
        let s = item.session
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Kind.ended.color.opacity(0.8))
                    .frame(width: 14)

                VStack(alignment: .leading, spacing: 3) {
                    Text(s.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: s.workspaceName == nil ? "terminal" : "rectangle.split.2x1")
                            .font(.system(size: 9.5))
                        Text(s.workspaceName ?? "fora do cmux").lineLimit(1)
                        Text("·")
                        Text("durou \(Fmt.ago(item.lived))")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    if let p = s.lastPrompt, !expanded {
                        Text(p).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text((item.approximate ? "+" : "") + Fmt.ago(ctx.date.timeIntervalSince(item.endedAt)))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .help(item.approximate ? "Encerrada com o app fechado: antes deste horário" : "Encerrada \(item.endedAt.formatted(date: .abbreviated, time: .shortened))")
                }
                .frame(minWidth: 44, alignment: .trailing)

                ContextRing(percent: s.contextPercent)
                    .opacity(0.6)
            }
            .padding(10)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    Divider().opacity(0.6)
                    if let p = s.lastPrompt {
                        InfoBlock(icon: "text.quote", title: "Último pedido") {
                            Text(p).font(.system(size: 11.5)).lineLimit(5).textSelection(.enabled)
                        }
                    }
                    HStack(spacing: 6) {
                        Tag(icon: "brain", text: "\(Fmt.tokens(s.contextTokens)) de \(Fmt.tokens(s.contextMax))")
                        Tag(icon: "cpu", text: s.shortModel)
                        Tag(icon: "folder", text: s.shortCwd)
                        Tag(icon: "calendar", text: item.endedAt.formatted(date: .abbreviated, time: .shortened))
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        Button { store.resume(item) } label: {
                            Label("Retomar", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.80, green: 0.42, blue: 0.30))
                        .help("Abre um workspace novo no cmux com claude --resume")

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("claude --resume \(s.sessionId)", forType: .string)
                            copied = true
                        } label: {
                            Label(copied ? "Copiado" : "Copiar comando", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }

                        Spacer(minLength: 0)

                        Button(role: .destructive) {
                            withAnimation(.snappy) { store.removeEnded(item) }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .help("Remover do histórico")
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(expanded ? 0.07 : hover ? 0.05 : 0.025))
        )
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

struct NotifyBlockedBanner: View {
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "bell.slash.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notificações do app bloqueadas no macOS")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("Enquanto isso, o aviso de fim chega pelo cmux, na aba da sessão.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Liberar") { NSWorkspace.shared.open(Notifier.settingsURL) }
                .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
    }
}
