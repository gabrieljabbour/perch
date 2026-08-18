import AppKit
import SwiftUI

struct CardVM: Identifiable {
    let id: String
    let project: String
    let agent: String
    let summary: String
    let cwd: String
    let location: String
    let updatedAt: Date?
    let isInput: Bool   // false => read-only info card
    let handle: Handle?
    let event: SessionEvent
    let status: String

    init(slot: Slot) {
        id = slot.id
        handle = slot.file?.handle
        let file = slot.file
        cwd = file?.cwd ?? ""
        project = SessionPresentation.projectName(project: file?.project ?? "", cwd: cwd)
        agent = SessionPresentation.agentName(file?.agent ?? "unknown")
        event = file?.event ?? .ended
        summary = SessionPresentation.summary(file?.summary ?? "", event: event)
        location = SessionPresentation.compactPath(cwd)
        updatedAt = file.flatMap { ISODate.parse($0.ts) }
        isInput = slot.file?.event == .needsInput && !slot.dismissed
        switch event {
        case .spawned: status = "starting"
        case .working: status = slot.isStaleWorking ? "working · stale" : "working"
        case .idle: status = "ready"
        case .needsInput:
            status = slot.file?.attention?.kind == .question ? "needs an answer" : "needs approval"
        case .blocked: status = "blocked"
        case .done: status = "done"
        case .failed: status = "failed"
        case .ended: status = "ended"
        }
    }
}

/// Triage cards: appear ONLY on exceptions (med/high needs_input).
/// Queue mode shows ≤3 cards + "N more waiting"; spotlight mode shows one tapped tile's card.
/// The panel orders out entirely when nothing needs the human.
@MainActor
final class CardPanelController: ObservableObject {
    @Published var cards: [CardVM] = []
    @Published var overflow: Int = 0
    @Published var spotlight: CardVM? = nil

    let store: SessionStore
    /// Right edge comes from the rail's pinned screen - never NSScreen.main
    /// (focus-following teleported cards to the wrong display, same bug class
    /// as the island's).
    var screenProvider: (() -> NSScreen)?

    /// Island top edge (screen y). Cards stack downward from here when set.
    var anchorTop: CGFloat?
    /// Island hover expansion suppresses cards: one information surface at a time.
    private var suppressed = false
    private let panel: NSPanel

    private static let panelWidth: CGFloat = 292
    /// Compact enough for a one-line update without dead space, with room for a
    /// two-line summary. The view uses this same value so panel math cannot drift.
    fileprivate static let cardHeight: CGFloat = 104
    private static let cardSpacing: CGFloat = 8

    init(store: SessionStore) {
        self.store = store
        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 132),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: CardPanelView(controller: self, store: store))
    }

    var queueCount: Int { store.attentionQueue.count }

    // MARK: - Store-driven refresh

    func refreshFromStore() {
        if let spot = spotlight {
            guard let slot = store.slots.first(where: { $0.id == spot.id }), slot.file != nil else {
                spotlight = nil
                refreshQueue()
                return
            }
            spotlight = CardVM(slot: slot)
            show()
            return
        }
        refreshQueue()
    }

    private func refreshQueue() {
        let q = store.attentionQueue
        cards = Array(q.prefix(3)).map(CardVM.init(slot:))
        overflow = max(q.count - 3, 0)
        if cards.isEmpty { hide() } else { show() }
    }

    // MARK: - View actions

    func showSpotlight(_ slot: Slot) {
        guard slot.file != nil else { return }
        spotlight = CardVM(slot: slot)
        // Expansion normally suppresses unsolicited triage cards. A spotlight is
        // explicitly requested by clicking a cube, so it is allowed to coexist
        // long enough for the cursor to reach its Open Session button.
        suppressed = false
        show()
    }

    func showQueue() {
        spotlight = nil
        refreshQueue()
    }

    func openTapped(_ vm: CardVM) {
        let result = FocusEngine.focus(handle: vm.handle, cwd: vm.cwd, project: vm.project)
        store.report(focus: FocusEngine.lastPermissionError ?? result.message)
        FocusEngine.lastPermissionError = nil
    }

    func snoozeTapped(_ vm: CardVM) {
        store.snooze(vm.id, seconds: 900)
        if spotlight?.id == vm.id { spotlight = nil }
        refreshFromStore()
    }

    func dismissTapped(_ vm: CardVM) {
        if vm.isInput { store.dismiss(vm.id) }
        if spotlight?.id == vm.id { spotlight = nil }
        refreshFromStore()
    }

    func suppress() {
        // A spotlight is solicited by clicking a cube. Only unsolicited queue
        // cards are hidden during hover expansion.
        guard spotlight == nil else { return }
        suppressed = true
        hide()
    }
    func unsuppress() { suppressed = false; refreshFromStore() }

    // MARK: - Panel geometry

    private func show() {
        guard !suppressed else { return }
        guard let screen = (screenProvider?() ?? NSScreen.main) else { return }
        var height: CGFloat = 20
        if spotlight != nil {
            height += Self.cardHeight + (queueCount > 0 ? 28 : 0)
        } else {
            let count = max(cards.count, 1)
            height += CGFloat(count) * Self.cardHeight
            height += CGFloat(max(count - 1, 0)) * Self.cardSpacing
            height += overflow > 0 ? 24 : 0
        }
        let railWidth = store.islandExpanded ? RailWindow.expandedWidth : RailWindow.collapsedWidth
        let x = screen.frame.maxX - railWidth - 8 - Self.panelWidth
        let top = anchorTop ?? (screen.frame.maxY - 64)
        let y = top - height
        panel.setFrame(NSRect(x: x, y: y, width: Self.panelWidth, height: height), display: false)
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel.orderOut(nil)
    }
}

struct CardPanelView: View {
    @ObservedObject var controller: CardPanelController
    @ObservedObject var store: SessionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let spot = controller.spotlight {
                CardView(
                    vm: spot,
                    now: store.now,
                    onOpen: { controller.openTapped(spot) },
                    onSnooze: spot.isInput ? { controller.snoozeTapped(spot) } : nil,
                    onDismiss: { controller.dismissTapped(spot) }
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
                if controller.queueCount > 0 {
                    Button(action: { controller.showQueue() }) {
                        Text("← All waiting (\(controller.queueCount))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            } else {
                ForEach(controller.cards) { vm in
                    CardView(
                        vm: vm,
                        now: store.now,
                        onOpen: { controller.openTapped(vm) },
                        onSnooze: { controller.snoozeTapped(vm) },
                        onDismiss: { controller.dismissTapped(vm) }
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if controller.overflow > 0 {
                    Text("\(controller.overflow) more waiting")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .animation(.easeOut(duration: 0.15), value: controller.spotlight?.id)
        .animation(.easeOut(duration: 0.15), value: controller.cards.map(\.id))
    }
}

struct CardView: View {
    let vm: CardVM
    let now: Date
    let onOpen: () -> Void
    let onSnooze: (() -> Void)?
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(vm.project)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(vm.status)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(statusColor)
            }
            HStack(spacing: 4) {
                Text(vm.agent)
                    .fontWeight(.medium)
                Text("·")
                Text(vm.location)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(updatedText)
                    .monospacedDigit()
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
            Text(vm.summary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                Button("Open session", action: onOpen)
                if let onSnooze {
                    Button("Snooze 15m", action: onSnooze)
                }
                Spacer(minLength: 0)
                Button("Dismiss", action: onDismiss)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
        }
        .padding(10)
        .frame(width: 272, height: CardPanelController.cardHeight, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
        )
    }

    private var updatedText: String {
        guard let updatedAt = vm.updatedAt else { return "update unknown" }
        let seconds = max(0, now.timeIntervalSince(updatedAt))
        if seconds < 10 { return "now" }
        if seconds < 60 { return "\(Int(seconds))s ago" }
        if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h ago" }
        return "\(Int(seconds / 86400))d ago"
    }

    private var statusColor: Color {
        switch vm.event {
        case .working: return .blue
        case .idle: return .gray
        case .needsInput: return .yellow
        case .blocked, .failed: return Palette.vermillion
        case .done: return .green
        case .spawned: return .purple
        case .ended: return .gray.opacity(0.5)
        }
    }
}
