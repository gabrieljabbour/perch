import AppKit
import SwiftUI
import Combine

// MARK: - Eyes (the bird)

/// Eyes are a pure function of agent state: blink (2.6-6.5s random), idle
/// saccades (never +x - the bird never glances into the wallpaper), pupils
/// track the cursor within ~400px, dilate +25% while anything is queued,
/// sleep after 5min all-quiet, wake instantly on any state change.
@MainActor
final class EyeModel: ObservableObject {
    @Published var lidScale: CGFloat = 1.0        // 1 = open, ~0.08 = closed
    @Published var pupilOffset: CGSize = .zero    // view coords (+y down), clamped ±2.2
    @Published var dilated = false                // pupils +25% while anything needs you
    @Published var asleep = false                 // 5 min all-quiet
    @Published var happy = false                  // closed-arc celebration, ~900ms

    var islandCenterProvider: (() -> CGPoint)?    // screen coords (AppKit origin)
    var allQuietProvider: (() -> Bool)?           // no working/blocked/needs_input anywhere

    private var blinkTask: Task<Void, Never>?
    private var saccadeTask: Task<Void, Never>?
    private var cursorTimer: Timer?
    private var quietSince = Date()
    private var cursorNear = false

    func start() {
        guard blinkTask == nil else { return }
        blinkTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 2.6...6.5) * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.blinkOnce()
            }
        }
        saccadeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 0.35...0.70) * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.saccade()
            }
        }
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pollCursor() }
        }
    }

    /// Any real state change wakes the bird instantly and resets the sleep clock.
    func poke() {
        quietSince = Date()
        if asleep {
            asleep = false
            withAnimation(.easeOut(duration: 0.12)) { lidScale = 1 }
        }
    }

    /// One-shot happy arcs on queue clear. Caller gates PERCH_FESTIVITY.
    func celebrate() {
        happy = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            self?.happy = false
        }
    }

    private func blinkOnce() {
        guard !asleep, !happy else { return }
        withAnimation(.easeInOut(duration: 0.08)) { lidScale = 0.08 }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard let self, !self.asleep, !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.08)) { self.lidScale = 1 }
        }
    }

    private func saccade() {
        guard !asleep, !happy, !cursorNear else { return }
        pupilOffset = CGSize(
            width: -CGFloat.random(in: 0.4...2.2),   // never toward the wallpaper
            height: CGFloat.random(in: -2.0...2.0)
        )
    }

    private func pollCursor() {
        if allQuietProvider?() == true {
            if Date().timeIntervalSince(quietSince) > 300, !asleep {
                asleep = true
                withAnimation(.easeInOut(duration: 0.25)) { lidScale = 0.08 }
            }
        } else {
            poke()
        }
        guard !asleep else { return }
        let loc = NSEvent.mouseLocation
        guard let c = islandCenterProvider?() else { cursorNear = false; return }
        let dx = loc.x - c.x
        let dy = -(loc.y - c.y)                      // AppKit y-up -> view y-down
        cursorNear = (dx * dx + dy * dy) < 400 * 400
        if cursorNear {
            let m: CGFloat = 2.2
            pupilOffset = CGSize(
                width: min(m, max(-m, dx / 40)),
                height: min(m, max(-m, dy / 40))
            )
        }
    }
}

// MARK: - Eye views

/// Smile arc for happy (queue-clear) eyes.
private struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.7)
        )
        return p
    }
}

struct EyesView: View {
    @ObservedObject var eyes: EyeModel
    var expanded: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            eye
            eye
        }
        // Expanded: face hugs the screen edge (right), above the tile column.
        .frame(maxWidth: .infinity, alignment: expanded ? .trailing : .center)
        .padding(.trailing, expanded ? 14 : 0)
        .frame(height: RailWindow.eyeH)
    }

    private var eye: some View {
        ZStack {
            if eyes.happy {
                SmileArc()
                    .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 9, height: 4.5)
            } else if eyes.asleep {
                RoundedRectangle(cornerRadius: 0.7)
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 9, height: 1.4)
            } else {
                Circle()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: 8, height: 8)
                Circle()
                    .fill(Color(white: 0.08))
                    .frame(width: 3.4, height: 3.4)
                    .scaleEffect(eyes.dilated ? 1.25 : 1.0)
                    .offset(x: eyes.pupilOffset.width, y: eyes.pupilOffset.height)
            }
        }
        .frame(width: 12, height: 12)
        .scaleEffect(y: (eyes.happy || eyes.asleep) ? 1 : eyes.lidScale)
    }
}

// MARK: - Expanded content (hover)

/// One signal row: state chip, project, verbatim ask, live wait time.
/// Tap opens the spotlight card (which carries the triage verbs).
private struct SignalRow: View {
    let slot: Slot
    let now: Date
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let f = slot.file {
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(TileView.color(for: f))
                        .frame(width: 18, height: 18)
                    Image(systemName: TileView.symbol(for: f))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(f.project.isEmpty ? "session" : f.project)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(waitText(f))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text(f.summary.isEmpty ? "needs you" : f.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
        }
        .frame(height: RailWindow.rowH - RailWindow.sectionGap)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private func waitText(_ f: SessionFile) -> String {
        guard let t = ISODate.parse(f.ts) else { return "" }
        let s = max(0, now.timeIntervalSince(t))
        if s < 60 { return "<1m" }
        if s < 3600 { return "\(Int(s / 60))m" }
        return "\(Int(s / 3600))h\(Int(s.truncatingRemainder(dividingBy: 3600) / 60))m"
    }
}

/// Quiet roster: everyone NOT waiting on you, compressed to mini chips.
/// Signal never averages; only quiet states compress.
private struct QuietRosterView: View {
    let quiet: [Slot]

    var body: some View {
        let shown = Array(quiet.prefix(14))
        HStack(spacing: 4) {
            ForEach(shown) { slot in
                if let f = slot.file {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(TileView.color(for: f))
                        .frame(width: 12, height: 12)
                        .opacity(f.event == .ended ? 0.5 : (slot.isStaleWorking ? 0.45 : 0.85))
                }
            }
            if quiet.count > shown.count {
                Text("+\(quiet.count - shown.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(height: RailWindow.rosterH)
    }
}

// MARK: - Rail view (collapsed tiles <-> expanded hover state)

struct RailView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var eyes: EyeModel
    let onTap: (Slot) -> Void

    @State private var stretchY: CGFloat = 1.0

    private var festivity: Bool {
        ProcessInfo.processInfo.environment["PERCH_FESTIVITY"] != "off"
    }

    var body: some View {
        let expanded = store.islandExpanded
        let queuedIDs = Set(store.attentionQueue.map(\.id))
        let liveFiles = store.slots.filter { $0.file != nil }
        let quiet = liveFiles.filter { !queuedIDs.contains($0.id) }
        let w = expanded ? RailWindow.expandedWidth : RailWindow.collapsedWidth
        // One pure function sizes BOTH this view and the panel. They can never disagree.
        let h = RailWindow.panelHeight(
            slotCount: store.slots.count,
            signalCount: store.attentionQueue.count,
            quietCount: quiet.count,
            expanded: expanded
        )

        VStack(spacing: RailWindow.eyeGap) {
            EyesView(eyes: eyes, expanded: expanded)
            if expanded {
                expandedContent(queue: store.attentionQueue, quiet: quiet)
            } else {
                collapsedContent(queuedIDs: queuedIDs)
            }
        }
        .padding(.vertical, RailWindow.padV)
        .padding(.horizontal, RailWindow.padH)
        .frame(width: w, height: h, alignment: .top)
        .background(IslandShape(tipRadius: expanded ? 16 : 8).fill(Color(white: 0.05)))
        .overlay(
            IslandShape(tipRadius: expanded ? 16 : 8)
                .stroke(Palette.confirm, lineWidth: 1.5)
                .opacity(rimOpacity)
                .allowsHitTesting(false)
        )
        .rotationEffect(.degrees(leanAngle), anchor: .center)
        .scaleEffect(y: stretchY, anchor: .center)
        .animation(.easeInOut(duration: 0.2), value: leanAngle)
        .onChange(of: store.queueClearTick) { _, _ in
            // Celebration = endings only, once, <=900ms, env kill switch.
            guard festivity else { return }
            eyes.celebrate()
            withAnimation(.easeInOut(duration: 0.45)) { stretchY = 1.08 }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                withAnimation(.easeInOut(duration: 0.45)) { stretchY = 1.0 }
            }
        }
    }

    @ViewBuilder
    private func collapsedContent(queuedIDs: Set<String>) -> some View {
        VStack(spacing: RailWindow.tileGap) {
            ForEach(store.slots) { slot in
                TileView(
                    slot: slot,
                    now: store.now,
                    queued: queuedIDs.contains(slot.id),
                    onTap: { onTap(slot) },
                    consumeEmphasis: { store.consumeEmphasis(slot.id) }
                )
            }
        }
    }

    @ViewBuilder
    private func expandedContent(queue: [Slot], quiet: [Slot]) -> some View {
        let signal = Array(queue.prefix(5))
        let extras = queue.count - signal.count
        VStack(alignment: .leading, spacing: RailWindow.sectionGap) {
            if signal.isEmpty {
                Text("nothing needs you")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: RailWindow.rowH - RailWindow.sectionGap)
            } else {
                VStack(alignment: .leading, spacing: RailWindow.sectionGap) {
                    ForEach(signal) { slot in
                        SignalRow(slot: slot, now: store.now, onTap: { onTap(slot) })
                    }
                }
            }
            if extras > 0 {
                Text("\(extras) more waiting")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: RailWindow.rosterH)
            }
            if !quiet.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 0.5)
                QuietRosterView(quiet: quiet)
            }
        }
    }

    /// Lean 4 degrees toward the tile that needs you (collapsed only - the
    /// expanded island lists signals explicitly, so no lean there).
    private var leanAngle: Double {
        guard !store.islandExpanded, let top = store.attentionQueue.first,
              let idx = store.slots.firstIndex(where: { $0.id == top.id }) else { return 0 }
        let center = Double(store.slots.count - 1) / 2.0
        if Double(idx) < center { return -4 }
        if Double(idx) > center { return 4 }
        return 0
    }

    /// Waiting escalation ceiling: steady amber rim at 10min, gentle breathe
    /// at 30min (one breath per 60s). Never red. Never faster.
    private var rimOpacity: Double {
        let w = store.oldestWait
        if w > 1800 {
            let phase = store.now.timeIntervalSinceReferenceDate
            return 0.45 + 0.15 * sin(2 * .pi * phase / 60)
        }
        if w > 600 { return 0.45 }
        return 0
    }
}

// MARK: - Rail window (the island panel)

/// The island: a notch-like capsule fused to the RIGHT screen edge, top
/// anchored, growing downward on expansion. Invisible when no agents exist
/// (no agents -> no island -> bird flew away).
@MainActor
final class RailWindow {
    static let collapsedWidth: CGFloat = 36
    static let expandedWidth: CGFloat = 260

    static let padV: CGFloat = 10
    static let padH: CGFloat = 6
    static let eyeH: CGFloat = 14
    static let eyeGap: CGFloat = 8
    static let tileH: CGFloat = 24
    static let tileGap: CGFloat = 6
    static let rowH: CGFloat = 40
    static let rosterH: CGFloat = 18
    static let sectionGap: CGFloat = 6

    private let panel: NSPanel
    private weak var store: SessionStore?
    private var cancellables = Set<AnyCancellable>()
    let eyes = EyeModel()

    private var hoverTimer: Timer?
    private var collapseAt: Date?

    /// The island lives on the RIGHTMOST display - "fused to the screen edge".
    /// NEVER NSScreen.main: .main follows keyboard focus, so on this machine's
    /// three displays every relayout while the user's focus moved teleported
    /// the island to another screen's right edge - i.e. a display seam, i.e.
    /// "stuck in the middle of the screen". Pinned once; re-pinned only when
    /// the display arrangement itself changes.
    private(set) var pinnedScreen: NSScreen

    static func pickScreen() -> NSScreen {
        NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    /// Island top edge in screen coords - cards anchor to this.
    var onLayout: ((CGFloat) -> Void)?

    init(store: SessionStore, onTap: @escaping (Slot) -> Void) {
        self.store = store
        self.pinnedScreen = RailWindow.pickScreen()
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: RailWindow.collapsedWidth, height: 96),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.contentView = NSHostingView(rootView: RailView(store: store, eyes: eyes, onTap: onTap))

        eyes.islandCenterProvider = { [weak self] in
            guard let self else { return .zero }
            let f = self.panel.frame
            // The face sits top-right of the island (near the bezel edge).
            return CGPoint(x: f.maxX - 18, y: f.maxY - RailWindow.padV - RailWindow.eyeH / 2)
        }
        eyes.allQuietProvider = { [weak store] in
            guard let store else { return true }
            return !store.slots.contains { s in
                guard let f = s.file else { return false }
                return f.event == .working || f.event == .needsInput || f.event == .blocked
            }
        }
        eyes.start()

        // SwiftUI .onHover tracking areas go stale when the panel's frame
        // animates (= the "stuck-open island" bug), so hover is polled at
        // 15Hz instead: inside -> expand now; outside -> collapse after a
        // 250ms grace. Deterministic.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pollHover() }
        }

        store.$slots
            .sink { [weak self] _ in
                guard let self, let store = self.store else { return }
                self.eyes.poke()
                self.eyes.dilated = !store.attentionQueue.isEmpty
                self.relayout()
            }
            .store(in: &cancellables)

        store.$islandExpanded
            .removeDuplicates()
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pinnedScreen = RailWindow.pickScreen()
                self.relayout()
            }
        }
        relayout()
    }

    /// Poll-driven hover: inside -> expand immediately; outside -> collapse
    /// after 250ms grace so the island never sticks open and never flickers.
    private func pollHover() {
        guard let store, panel.isVisible else { return }
        let loc = NSEvent.mouseLocation
        // Small grace margin so edge wobbles don't flicker.
        let inside = panel.frame.insetBy(dx: -6, dy: -6).contains(loc)
        if inside {
            collapseAt = nil
            if !store.islandExpanded { store.islandExpanded = true }
        } else if store.islandExpanded {
            if collapseAt == nil { collapseAt = Date().addingTimeInterval(0.25) }
            if let d = collapseAt, Date() >= d {
                collapseAt = nil
                store.islandExpanded = false
            }
        } else {
            collapseAt = nil
        }
    }

    private func relayout() {
        guard let store else { return }
        let screen = pinnedScreen
        let anyVisible = store.slots.contains { $0.file != nil }
        if !anyVisible {
            collapseAt = nil
            if store.islandExpanded { store.islandExpanded = false }
            if panel.isVisible { panel.orderOut(nil) }   // the island vanishes entirely
            return
        }
        let expanded = store.islandExpanded
        let queuedIDs = Set(store.attentionQueue.map(\.id))
        let quietCount = store.slots.filter { $0.file != nil && !queuedIDs.contains($0.id) }.count
        let width = expanded ? RailWindow.expandedWidth : RailWindow.collapsedWidth
        let height = Self.panelHeight(
            slotCount: store.slots.count,
            signalCount: store.attentionQueue.count,
            quietCount: quietCount,
            expanded: expanded
        )
        // Anchor the island's TOP edge to where the centered collapsed island's
        // top sits - expansion grows downward, the face never jumps.
        let anchorH = Self.panelHeight(slotCount: store.slots.count, signalCount: 0, quietCount: 0, expanded: false)
        let x = screen.frame.maxX - width
        var y = screen.visibleFrame.midY + anchorH / 2 - height
        y = max(y, screen.visibleFrame.minY + 8)   // keep on-screen at swarm scale
        let frame = NSRect(x: x, y: y, width: width, height: height)
        onLayout?(y + height)

        // IDEMPOTENT: one funnel computes the desired state and applies it
        // atomically. No NSAnimationContext/animator - the 0.18s frame tween
        // fought SwiftUI's fixed-size layout (clipped, mangled rows) and raced
        // with repeat relayouts. Instant geometry; SwiftUI owns the flair.
        let visible = panel.isVisible
        if visible && panel.frame == frame { return }
        panel.setFrame(frame, display: visible)
        if !visible {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }

    /// Single source of truth for island height - used by BOTH the panel and
    /// the SwiftUI view, so they can never disagree. (The fittingSize
    /// experiment did disagree; never again.)
    static func panelHeight(slotCount n: Int, signalCount: Int, quietCount: Int, expanded: Bool) -> CGFloat {
        var h = padV * 2 + eyeH + eyeGap
        if !expanded {
            return h + CGFloat(n) * tileH + CGFloat(max(n - 1, 0)) * tileGap
        }
        let nSig = min(signalCount, 5)
        h += nSig > 0
            ? CGFloat(nSig) * (rowH - sectionGap) + CGFloat(nSig - 1) * sectionGap
            : (rowH - sectionGap)
        let extras = signalCount - nSig
        if extras > 0 { h += sectionGap + rosterH }
        if quietCount > 0 { h += sectionGap + 0.5 + sectionGap + rosterH }
        return h
    }
}

/// MacBook-notch silhouette: convex tip corners at the notch's own radius, and
/// slight concave fillets where the top/bottom walls melt into the bezel edge.
struct IslandShape: Shape {
    var tipRadius: CGFloat = 8    // ~ MacBook notch corner
    var fillet: CGFloat = 5       // subtle weld where walls rise into the bezel

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = min(tipRadius, w / 2)
        let f = min(fillet, h / 2)
        var p = Path()
        p.move(to: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - f, y: f),
                       control: CGPoint(x: w, y: f))
        p.addLine(to: CGPoint(x: r, y: f))
        p.addQuadCurve(to: CGPoint(x: 0, y: f + r),
                       control: CGPoint(x: 0, y: f))
        p.addLine(to: CGPoint(x: 0, y: h - f - r))
        p.addQuadCurve(to: CGPoint(x: r, y: h - f),
                       control: CGPoint(x: 0, y: h - f))
        p.addLine(to: CGPoint(x: w - f, y: h - f))
        p.addQuadCurve(to: CGPoint(x: w, y: h),
                       control: CGPoint(x: w, y: h - f))
        p.closeSubpath()
        return p
    }
}
