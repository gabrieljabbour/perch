import Foundation
import Combine

/// Watches ~/.agents/sessions/*.json and maintains the fixed-position rail slots.
/// Registry files are the source of truth (see spec/ASE.md).
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var slots: [Slot] = []

    /// Heartbeat for time-derived UI (waiting arcs, rim glow). Updates every tick.
    @Published private(set) var now = Date()

    /// Island hover expansion — pure UI state (view-driven, not agent truth).
    @Published var islandExpanded = false

    /// Which session the cursor is on, if any — pure UI state, like islandExpanded.
    ///
    /// This is the most dangerous variable in the expanded design: every layout bug
    /// this project has shipped was a value that should not have affected layout
    /// affecting it. It drives the keel's text and the row/tile cross-highlight and
    /// NOTHING ELSE. It must never reach RailWindow.panelHeight — which is why that
    /// function does not take it, and why perch-check's hover-row-static asserts the
    /// island's rect is invariant while this changes.
    @Published var hoveredSlotID: String?

    /// The session whose terminal the user is actually looking at, when Perch can tell
    /// (see `FocusPresence`). Like `hoveredSlotID` this is pure presentation: it must
    /// never reach the sizing path, and nil means "cannot tell", never "none".
    @Published var focusedSlotID: String?

    /// True while a context menu is open. An open NSMenu swallows mouse-moved events
    /// but the hover poll keeps running, so without this the island collapses out from
    /// under its own menu.
    @Published var islandPinned = false

    /// What the last click at a terminal accomplished, shown in the keel for a few
    /// seconds. A jump affordance that silently does nothing is the trust-collapse
    /// failure this product exists to avoid, so every outcome — including "I only
    /// copied the path" — is said out loud.
    @Published var focusMessage: String?
    private var focusMessageTask: Task<Void, Never>?

    func report(focus message: String) {
        focusMessage = message
        focusMessageTask?.cancel()
        focusMessageTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.focusMessage = nil
        }
    }

    /// Increments exactly once per queue-drain transition (nothing needs the human).
    /// Drives the one-shot "queue-clear stretch". at-most-once by construction.
    @Published private(set) var queueClearTick = 0
    private var lastQueueCount = 0

    /// Fires when a session transitions INTO needs_input (and isn't suppressed).
    var onNeedsInput: ((Slot) -> Void)?
    /// Fires after any accepted change (drives card refresh).
    var onChange: (() -> Void)?

    let sessionsDir: URL
    let demo: Bool
    private var timer: Timer?
    private var demoTick = 0
    /// Island-wide motion budget: at most one emphasis pulse per 2s,
    /// and same-ish events within that window coalesce (no fanfare spam).
    private var lastEmphasisAt = Date.distantPast
    private var demoSessions: [DemoSession] = []
    /// Demo-only: one pinned need gets a fixed ~8min-old ts so the waiting arc
    /// shows (and the rim glow arrives ~2min into watching). Session is NOT
    /// doctored to look older in any other way.
    private var demoAgedTs: [Int: String] = [:]

    init(demo: Bool = ProcessInfo.processInfo.environment["PERCH_DEMO"] == "1") {
        self.demo = demo
        // ASE_HOME, like every emitter honours it (spec/ASE.md §6). The consumer
        // ignoring it meant a test could point the emitters at a scratch registry and
        // then unknowingly assert against the real one.
        let root = ProcessInfo.processInfo.environment["ASE_HOME"].flatMap {
            $0.isEmpty ? nil : URL(fileURLWithPath: $0)
        } ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".agents", isDirectory: true)
        self.sessionsDir = root.appendingPathComponent("sessions", isDirectory: true)
    }

    /// PERCH_SCENARIO seeds a FROZEN set of sessions and then changes nothing —
    /// the demo driver's random churn makes a UI check unreproducible, and a
    /// check you can't repeat can't gate a change. Format: comma-separated ASE
    /// event names, one per slot, position = slot index.
    ///
    ///   PERCH_SCENARIO=needs_input,working,idle
    ///   PERCH_SCENARIO=working,working,needs_input,idle,working   # need off-centre
    ///
    /// This is what makes "does the lean clip at slot 0 with 5 agents?" a
    /// question a machine can answer the same way twice.
    private func seedScenario(_ spec: String) {
        let events = spec.split(separator: ",").compactMap {
            SessionEvent(rawValue: $0.trimmingCharacters(in: .whitespaces))
        }
        for (i, event) in events.enumerated() {
            let s = DemoSession(id: "scenario-\(i)", project: SessionStore.demoProjects[i % 5], offset: 0)
            apply(freshDemoFile(index: i, session: s, event: event))
        }
        evaluateQueueClear()
        onChange?()
        print("[Perch] scenario slots=\(events.count) spec=\(spec)")
    }

    func start() {
        if !demo {
            try? FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        }
        print("[Perch] started demo=\(demo) sessions-dir=\(sessionsDir.path)")

        if let spec = ProcessInfo.processInfo.environment["PERCH_SCENARIO"], !spec.isEmpty {
            now = Date()
            seedScenario(spec)
            // Heartbeat only — `now` still advances so waiting arcs/rim render,
            // but no session ever changes state.
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.now = Date() }
            }
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: demo ? 2.5 : 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        tick()
    }

    private func tick() {
        now = Date()
        if demo { demoStep() } else { scan() }
    }

    /// Live slots: have a registry file and haven't ended.
    var liveSlots: [Slot] { slots.filter(\.isLive) }

    /// One-shot transition detector: queue had entries, now it doesn't.
    private func evaluateQueueClear() {
        let q = attentionQueue.count
        if lastQueueCount > 0 && q == 0 { queueClearTick += 1 }
        lastQueueCount = q
    }

    // MARK: - Registry scanning

    /// A registry entry this old is abandoned, whatever it claims (see spec/ASE.md
    /// §1 staleness). Harnesses die without emitting `ended`, so a killed Claude
    /// Code would otherwise leave `needs_input` in the registry forever: a ghost
    /// tile asking for input nobody can give, and a permanent amber rim. Tiered,
    /// because the cost of being wrong is not symmetric — dropping a real ask is
    /// worse than keeping a dead `working` tile, so asks get hours and everything
    /// else gets minutes. A live `handle.pid` overrides all of this (see liveness).
    static let abandonedAfterAsk: TimeInterval = 6 * 3600
    static let abandonedAfterOther: TimeInterval = 20 * 60
    /// Calm open terminals are intentionally remembered for the same one-day
    /// horizon as the rail/library policy. A dead reported PID still ends now.
    static let abandonedAfterCalm: TimeInterval = 24 * 3600

    /// How long an ended tile stays on the rail as a dimmed stub, then as a gap,
    /// before the slot is removed and its registry file cleaned up.
    static let endedFadeAfter: TimeInterval = 10        // dim -> gap
    static let gapClosesAfter: TimeInterval = 120       // gap -> slot removed
    static let registryRetention: TimeInterval = 600    // then delete the file

    /// Sessions this store has retired, keyed to the exact event `ts` it retired.
    ///
    /// Without this a lingering registry file RESURRECTS its slot on the very next
    /// scan: pruneEnded() nils the tile, scan() re-reads the same file, apply()
    /// repopulates it, forever. That loop is why the rail accumulated 17 dead tiles
    /// for 2 open terminals — and a plain Set was not enough, because a session
    /// retired for a DEAD PID keeps a non-ended file on disk, so it was re-synthesised
    /// and its gap timer reset on every tick.
    ///
    /// Keyed by `ts` rather than a bare id so a session that genuinely comes back —
    /// same id, newer event — is picked up again instead of being ignored forever.
    private var retired: [String: String] = [:]

    /// Internal so QA regression tests can drive scans deterministically.
    func scan() {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: sessionsDir.path) else { return }
        var changed = false
        var seen = Set<String>()
        for name in names.sorted() where name.hasSuffix(".json") {
            let url = sessionsDir.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  var f = try? JSONDecoder().decode(SessionFile.self, from: data) else {
                // A file that EXISTS but does not parse is not a disappearance.
                // A non-conforming emitter caught mid-frame, a truncated write, or a
                // permission blip must not end a live slot: doing so synthesised an
                // `ended` event and then resurrected the session on the next good
                // frame, firing a fresh needs_input pulse each time. The registry is
                // keyed by filename (spec §6), so presence counts even unparsed.
                let idFromName = String(name.dropLast(".json".count))
                if FileManager.default.fileExists(atPath: url.path) { seen.insert(idFromName) }
                continue
            }
            // A missing or malformed ts tells us nothing about freshness, and "no
            // evidence" must never mean "fresh": an emitter that died mid-write would
            // otherwise escape every staleness/abandonment tier and could hold a
            // needs_input tile forever. Maximally old is the honest floor.
            let age = ISODate.parse(f.ts).map { now.timeIntervalSince($0) } ?? .greatestFiniteMagnitude

            // Housekeeping the spec explicitly permits (§6): an ended session past
            // the retention window is deleted, so it stops being rediscovered on
            // every launch. Perch is the only consumer, and the emitter is gone.
            if f.event == .ended, age > Self.registryRetention {
                try? FileManager.default.removeItem(at: url)
                retired[f.session] = f.ts
                continue
            }
            // This exact event has already been dealt with, or the session ended
            // before this app even started: not news either way.
            if retired[f.session] == f.ts { continue }
            if f.event == .ended, age > Self.endedFadeAfter, slots.allSatisfy({ $0.id != f.session }) {
                retired[f.session] = f.ts
                continue
            }
            seen.insert(f.session)

            // Liveness beats timeouts: if the emitter told us which process owns its
            // terminal and that process is gone, the session is over now, not in
            // twenty minutes.
            if f.event != .ended, f.handle?.processAlive == false {
                f = f.replacingEvent(.ended, summary: "terminal closed")
                // The emitter is gone, so this file will never change again: retire
                // the event now, or every tick re-synthesises the ending and resets
                // the tile's fade-and-close timer.
                retired[f.session] = f.ts
            } else if f.event != .ended {
                let limit: TimeInterval
                if f.event == .needsInput || f.event == .blocked {
                    limit = Self.abandonedAfterAsk
                } else if f.event == .idle || f.event == .done {
                    limit = Self.abandonedAfterCalm
                } else {
                    limit = Self.abandonedAfterOther
                }
                if age > limit {
                    f = f.replacingEvent(.ended, summary: "abandoned (no events)")
                    retired[f.session] = f.ts
                }
            }
            if apply(f) { changed = true }
        }
        // A registry file that DISAPPEARED is a session that is over: retention
        // cleanup, `rm`, or a wiped ~/.agents. Nothing else noticed removals, so
        // a tile deleted from the registry sat on the rail until the app was
        // restarted. (Registry writes are tmp+rename per spec, so a file is
        // never transiently absent — a miss here is always a real deletion.)
        for slot in slots where slot.file != nil && !seen.contains(slot.id)
                                && retired[slot.id] == nil {
            if let gone = slot.file?.replacingEvent(.ended, summary: "registry entry removed"),
               apply(gone) { changed = true }
        }
        if pruneEnded() { changed = true }
        evaluateQueueClear()
        if changed { onChange?() }
    }

    // MARK: - Merge (shared by scanner and demo driver)

    /// @returns true if visible state changed.
    @discardableResult
    func apply(_ f: SessionFile) -> Bool {
        let now = Date()
        if let i = slots.firstIndex(where: { $0.id == f.session }) {
            var s = slots[i]
            let old = s.file
            if let old, old.event == f.event, old.ts == f.ts, old.summary == f.summary { return false }
            // Never let an older event overwrite a newer one (M-APP-4): a restarted
            // emitter replaying state or a skewed clock would otherwise regress the
            // tile — e.g. a stale needs_input would re-fire attention. Spec §2:
            // consumers show the newest summary.
            if let old,
               let oldTs = ISODate.parse(old.ts), let newTs = ISODate.parse(f.ts),
               newTs < oldTs { return false }
            if old?.event == .needsInput && f.event != .needsInput {
                s.dismissed = false      // closing an ask resets the episode: the next ask is fresh
                s.snoozedUntil = nil
            }
            if f.event == .needsInput && old?.event != .needsInput, now.timeIntervalSince(lastEmphasisAt) >= 2 {
                s.emphasisNeedsInput = true; lastEmphasisAt = now
            }
            if f.event == .failed && old?.event != .failed, now.timeIntervalSince(lastEmphasisAt) >= 2 {
                s.emphasisFailed = true; lastEmphasisAt = now
            }
            if f.event == .ended {
                if s.endedAt == nil { s.endedAt = now }   // first ending wins the clock
            } else {
                s.endedAt = nil
            }
            s.file = f
            slots[i] = s
            if f.event == .needsInput && old?.event != .needsInput { maybeNotify(s) }
            return true
        }
        // New session: append at the BOTTOM. Slots never reorder, never compact.
        var s = Slot(id: f.session, file: f)
        if f.event == .ended { s.endedAt = now }
        if f.event == .needsInput, now.timeIntervalSince(lastEmphasisAt) >= 2 {
            s.emphasisNeedsInput = true; lastEmphasisAt = now
        }
        slots.append(s)
        if f.event == .needsInput { maybeNotify(s) }
        return true
    }

    private func maybeNotify(_ s: Slot) {
        guard s.file?.event == .needsInput, !s.dismissed else { return }
        if let until = s.snoozedUntil, until > Date() { return }
        if s.file?.attention?.priority == .low { return }            // exception-only: low never interrupts
        if let exp = s.file?.attention?.expires, let d = ISODate.parse(exp), d < Date() { return }
        onNeedsInput?(s)
    }

    /// An ended session dims for `endedFadeAfter`, becomes a gap, and then the slot
    /// itself is removed after `gapClosesAfter`.
    ///
    /// The gap exists so "something finished there" is visible for a moment. Keeping
    /// it forever is how the rail grew to 17 dead tiles for 2 open terminals — and
    /// worse, the old code nilled the tile while leaving the registry file on disk,
    /// so the next scan() read the same `ended` file and repopulated the slot. It
    /// flickered out and back every 10s indefinitely.
    ///
    /// Position discipline protects LIVE sessions: a tile's place is its identity
    /// while it has something to say. A gap left by a session that ended two minutes
    /// ago carries no information, so closing it is not a violation — never closing
    /// it means the island grows all day and eventually is mostly holes.
    @discardableResult
    private func pruneEnded() -> Bool {
        var changed = false
        let now = Date()
        for i in slots.indices where slots[i].file != nil {
            if let endedAt = slots[i].endedAt, now.timeIntervalSince(endedAt) > Self.endedFadeAfter {
                if let ts = slots[i].file?.ts { retired[slots[i].id] = ts }
                slots[i].file = nil          // endedAt is kept: it now times the gap
                changed = true
            }
        }
        let closable = slots.filter { s in
            s.file == nil && (s.endedAt.map { now.timeIntervalSince($0) > Self.gapClosesAfter } ?? true)
        }
        if !closable.isEmpty {
            for s in closable { retired[s.id] = s.file?.ts ?? retired[s.id] ?? "" }
            let ids = Set(closable.map(\.id))
            slots.removeAll { ids.contains($0.id) }
            changed = true
        }
        return changed
    }

    // MARK: - User actions

    func snooze(_ id: String, seconds: TimeInterval = 900) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[i].snoozedUntil = Date().addingTimeInterval(seconds)
        evaluateQueueClear()
        onChange?()
    }

    func dismiss(_ id: String) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[i].dismissed = true
        evaluateQueueClear()
        onChange?()
    }

    /// Demo-only: replace a slot in place (same screen position) when a pruned
    /// demo session respawns, so the island doesn't grow over time.
    func respawnInSlot(oldId: String, _ f: SessionFile) {
        if let i = slots.firstIndex(where: { $0.id == oldId }) {
            slots[i] = Slot(id: f.session, file: f)
        } else {
            apply(f)
        }
    }

    /// Called by TileView after a one-shot emphasis has played; prevents replay.
    func consumeEmphasis(_ id: String) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        if slots[i].emphasisNeedsInput || slots[i].emphasisFailed {
            slots[i].emphasisNeedsInput = false
            slots[i].emphasisFailed = false
        }
    }

    /// Med/high needs_input sessions waiting on the human: high first, oldest within a priority.
    var attentionQueue: [Slot] {
        slots.filter { s in
            guard let f = s.file, f.event == .needsInput, !s.dismissed else { return false }
            if let until = s.snoozedUntil, until > Date() { return false }
            if let exp = f.attention?.expires, let d = ISODate.parse(exp), d < Date() { return false }
            return f.attention?.priority != .low
        }.sorted { a, b in
            let ah = a.file?.attention?.priority == .high
            let bh = b.file?.attention?.priority == .high
            if ah != bh { return ah }
            return (a.file?.ts ?? "") < (b.file?.ts ?? "")
        }
    }

    /// Seconds the oldest currently-waiting need has been waiting (0 = nothing waiting).
    /// Drives the waiting arc, lean, rim glow — escalation is time + queue shape, not motion.
    var oldestWait: TimeInterval {
        attentionQueue.compactMap { $0.file.flatMap { f in ISODate.parse(f.ts) } }
            .map { now.timeIntervalSince($0) }.max() ?? 0
    }

    // MARK: - Demo mode (PERCH_DEMO=1): synthetic sessions exercise every state hands-free.

    private struct DemoSession {
        var id: String
        var project: String
        var offset: Int
        var hold: Int = 0   // ticks to stay silent after `ended` (lets tile fade + gap show)
    }

    private static let demoProjects = ["perch-app", "aunt-site", "tax-bot", "notes-graph", "game-proto"]
    private static let demoPattern: [SessionEvent] = [
        .working, .working, .idle, .needsInput, .working, .blocked,
        .working, .done, .working, .failed, .working, .done, .idle, .ended,
    ]

    private func demoStep() {
        demoTick += 1
        if demoTick == 1 {
            demoSessions = SessionStore.demoProjects.enumerated().map {
                DemoSession(id: UUID().uuidString, project: $0.element, offset: $0.offset * 2)
            }
            for (i, s) in demoSessions.enumerated() { emitDemo(index: i, s: s, event: .spawned) }
            evaluateQueueClear()
            onChange?()
            return
        }
        var changed = false
        for i in demoSessions.indices {
            var s = demoSessions[i]
            if s.hold > 0 {                       // silent hold after `ended`
                s.hold -= 1
                demoSessions[i] = s
                continue
            }
            let alive = slots.contains(where: { $0.id == s.id && $0.file != nil })
            if !alive {                           // slot was pruned: respawn INTO THE SAME SLOT
                let oldId = s.id                  // (demo keeps the island stable; a real new
                s.id = UUID().uuidString          //  session would still append at the bottom)
                demoSessions[i] = s
                respawnInSlot(oldId: oldId, freshDemoFile(index: i, session: s, event: .spawned))
                changed = true
                continue
            }
            let event = SessionStore.demoPattern[(demoTick + s.offset) % SessionStore.demoPattern.count]
            if event == .ended { s.hold = 5 }
            demoSessions[i] = s
            if apply(freshDemoFile(index: i, session: s, event: event)) { changed = true }
        }
        if pruneEnded() { changed = true }
        evaluateQueueClear()
        if changed { onChange?() }
    }

    private func emitDemo(index: Int, s: DemoSession, event: SessionEvent) {
        apply(freshDemoFile(index: index, session: s, event: event))
    }

    private func freshDemoFile(index: Int, session s: DemoSession, event: SessionEvent) -> SessionFile {
        let summaries: [SessionEvent: String] = [
            .spawned: "Session started",
            .working: "Editing files in \(s.project)",
            .idle: "Waiting for next instruction",
            .needsInput: index % 2 == 0 ? "Approve git push to main?" : "Permission: edit package.json",
            .blocked: "Blocked: missing API key in .env",
            .done: "Finished current task",
            .failed: "Build command exited 1",
            .ended: "Session closed",
        ]
        // v2 demo mix: even = quick confirm (high), odd = open question (med).
        let kind: AttentionKind = index % 2 == 0 ? .confirm : .question
        // One pinned need (index 0 = perch-app, the "Godzilla agent") looks ~8min
        // old so the waiting arc is visible and the rim glow shows up ~2min in.
        var ts = ISODate.now()
        if event == .needsInput, index == 0 {
            if demoAgedTs[index] == nil { demoAgedTs[index] = ISODate.from(Date().addingTimeInterval(-480)) }
            ts = demoAgedTs[index]!
        } else {
            demoAgedTs[index] = nil
        }
        return SessionFile(
            session: s.id,
            agent: "demo",
            project: s.project,
            cwd: "/Users/demo/dev/\(s.project)",
            ts: ts,
            event: event,
            summary: summaries[event] ?? "",
            attention: event == .needsInput
                ? Attention(priority: index % 2 == 0 ? .high : .med, kind: kind, expires: nil)
                : nil
        )
    }
}
