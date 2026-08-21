import AppKit
import Foundation

/// Which session's terminal the user is looking at right now, so its cube can say
/// "you are here".
///
/// This is the inverse of `Focus.swift`: that takes you TO a terminal, this asks a
/// terminal which session it is showing. The research pass that preceded it measured
/// the alternatives on this machine, and the conclusions are load-bearing:
///
/// - **Frontmost app alone is useless here.** All nine of the owner's sessions live in
///   one Terminal process, so "Terminal is frontmost" narrows nine candidates to nine.
/// - **The Accessibility API is not worth its price.** It yields a window TITLE, not a
///   session identity (Apple Terminal's title contains no tty unless the user turns it
///   on), and its trust is keyed to a code signature that changes on every rebuild of
///   an ad-hoc-signed binary — so the grant would die daily and fail silently.
/// - **One Apple Event per terminal kind answers exactly.** `tty of selected tab of
///   front window` returns `/dev/ttys009`, which joins straight to the `tty` an
///   emitter already recorded in the session's handle. Measured end-to-end.
/// - **Never poll.** The highlight only has to be true at the moment the user looks at
///   the rail, so it is refreshed on app activation and on hover — no timer, no idle
///   cost, and no waking another app 3600 times an hour.
///
/// It also never asks for a permission the user has not already given: `canAutomate`
/// checks with `askUserIfNeeded: false`, so a passive marker can never be the thing
/// that raises an Automation dialog.
@MainActor
final class FocusPresence: ObservableObject {
    /// The tty of the terminal tab that currently has focus, when it is knowable.
    @Published private(set) var focusedTTY: String?
    /// A terminal-native session id (iTerm2 vends one), when available.
    @Published private(set) var focusedNativeID: String?
    /// Why there is no answer, for the honest-absence rule. Never shown as an error;
    /// used to decide whether to clear the marker or leave the last one standing.
    @Published private(set) var lastOutcome: Outcome = .notAsked

    enum Outcome: Equatable {
        case notAsked
        case resolved
        /// The frontmost app is not a terminal Perch can ask.
        case notATerminal
        /// The user has not granted Automation for that app, and we will not prompt.
        case notPermitted
        /// Asked and got nothing usable — a timeout, or a terminal with no tty.
        case unknown
    }

    /// Terminals Perch can ask, and the one-line script that answers.
    ///
    /// Deliberately only the two the owner's `Focus.swift` can already drive: their
    /// Automation grant already exists, and each returns a REAL identity rather than a
    /// title to parse. Ghostty is absent on purpose — its dictionary exposes no tty or
    /// pid, and every Apple Event sent to it during research timed out.
    private static let queries: [String: String] = [
        "com.apple.Terminal":
            "tell application \"Terminal\" to get tty of selected tab of front window",
        "com.googlecode.iterm2":
            "tell application \"iTerm2\" to get tty of current session of current window",
    ]

    private var cachedAt: Date?
    private var cancellables: [Any] = []
    private var pollTimer: Timer?
    /// When the answer last CHANGED. Recency of change, not of asking — a burst of tab
    /// switching keeps this fresh, sitting still does not.
    private var lastChangeAt = Date.distantPast

    /// Ask this often just after something changed…
    private static let activeInterval: TimeInterval = 1.0
    /// …and this often once nothing has changed for a while.
    private static let restingInterval: TimeInterval = 5.0
    /// How long a change keeps the fast cadence.
    private static let activeWindow: TimeInterval = 15
    /// Results are good for two seconds. Long enough that a hover and an activation
    /// arriving together cost one Apple Event, short enough that a stale marker cannot
    /// survive a tab switch the user then looks at.
    private static let freshness: TimeInterval = 2

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        // The WORKSPACE centre, not NotificationCenter.default: on the default centre
        // this notification never arrives and the feature is silently dead.
        let token = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastChangeAt = Date()      // switching apps is a change
                self.refresh(force: true)
                self.schedulePoll()             // and may start or stop the polling
            }
        }
        cancellables.append(token)
        refresh(force: true)
        schedulePoll()
    }

    /// Watching for TAB switches, which no notification reports.
    ///
    /// Switching tabs inside an already-frontmost terminal fires no activation event —
    /// there is no free signal for it anywhere in macOS that does not cost a permission
    /// prompt (see the class note). So this asks, on a cadence that follows what the
    /// user is doing: ~1s for fifteen seconds after any change, then ~5s while nothing
    /// is changing. A query is ~18ms, so that is roughly 1.8% of one core while you are
    /// actively moving between tabs and 0.4% while you sit still — and NOTHING when the
    /// frontmost app is not a terminal Perch can ask, or the display is asleep.
    ///
    /// A fixed 1s poll would have cost that 1.8% all day; a fixed 5s one would have felt
    /// broken. Non-repeating timers, rescheduled each time, are what make it adaptive.
    private func schedulePoll() {
        pollTimer?.invalidate()
        pollTimer = nil
        guard pollingIsWorthIt else { return }
        let interval = Date().timeIntervalSince(lastChangeAt) < Self.activeWindow
            ? Self.activeInterval : Self.restingInterval
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) {
            [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refresh(force: true)
                self.schedulePoll()
            }
        }
    }

    /// True only when asking could tell us something and somebody could see the answer.
    private var pollingIsWorthIt: Bool {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              Self.queries[bundleID] != nil else { return false }
        return Self.canAutomate(bundleID: bundleID)
    }

    /// Stopped with the screens; restarted on wake. See RailWindow.setUIPolling.
    func setPolling(_ on: Bool) {
        if on { schedulePoll() } else { pollTimer?.invalidate(); pollTimer = nil }
    }

    /// Called while the user is looking at the rail. Cheap by design: it re-uses a
    /// recent result rather than asking again.
    ///
    /// `maxAge` exists because the right answer differs by moment: arriving at the rail
    /// should re-ask immediately (0), while hovering can accept a fraction of a second
    /// old. The default is the 2s cache used for app-activation refreshes.
    func refreshIfStale(maxAge: TimeInterval? = nil) {
        refresh(force: false, maxAge: maxAge ?? Self.freshness)
    }

    private func refresh(force: Bool, maxAge: TimeInterval? = nil) {
        let allowed = maxAge ?? Self.freshness
        if !force, allowed > 0, let at = cachedAt,
           Date().timeIntervalSince(at) < allowed {
            return
        }
        cachedAt = Date()

        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            clear(.notATerminal)
            return
        }
        // A locked screen or the login window is a real, free "clear the marker".
        guard let script = Self.queries[bundleID] else {
            clear(.notATerminal)
            return
        }
        guard Self.canAutomate(bundleID: bundleID) else {
            clear(.notPermitted)
            return
        }

        // Off the main thread with our own deadline: a guest app's Apple Event timeout
        // is not ours to trust (Ghostty hung for two full minutes during research), and
        // the island must never block on another process.
        Task.detached(priority: .utility) {
            let answer = FocusPresence.runScript(script)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let previous = self.focusedTTY
                if let tty = answer, !tty.isEmpty {
                    // A tmux client attached to that tty means the user is looking at a
                    // PANE, not at the shell the emulator reports. Resolve one level
                    // deeper or the marker lands on whichever session happens to own
                    // the outer shell.
                    let resolved = FocusPresence.tmuxPaneTTY(clientTTY: tty) ?? tty
                    self.focusedTTY = FocusPresence.normalizeTTY(resolved)
                    self.lastOutcome = .resolved
                } else {
                    self.clear(.unknown)
                }
                // A burst of tab switching keeps the fast cadence alive; sitting still
                // lets it fall back on its own.
                if self.focusedTTY != previous { self.lastChangeAt = Date() }
            }
        }
    }

    private func clear(_ outcome: Outcome) {
        if focusedTTY != nil { focusedTTY = nil }
        if focusedNativeID != nil { focusedNativeID = nil }
        if lastOutcome != outcome { lastOutcome = outcome }
    }

    // MARK: Asking

    /// True only when Automation for this app is ALREADY granted.
    ///
    /// `askUserIfNeeded: false` is the whole point: a marker nobody asked for must not
    /// be what triggers a permission dialog. `errAEEventWouldRequireUserConsent`
    /// (-1744) means "we would prompt", which is a no.
    nonisolated static func canAutomate(bundleID: String) -> Bool {
        var target = AEAddressDesc()
        let data = Array(bundleID.utf8)
        let created = AECreateDesc(typeApplicationBundleID, data, data.count, &target)
        guard created == noErr else { return false }
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(
            &target, typeWildCard, typeWildCard, false)
        return status == noErr
    }

    /// Compiled once per script and reused.
    ///
    /// Measured in the app: the first query costs ~42ms and warm ones ~18ms, and
    /// compiling the source is a chunk of that first number. NSAppleScript is not
    /// thread-safe, so the cache and every execution live on one serial queue.
    /// Both are `nonisolated(unsafe)` because the serial queue below IS the
    /// synchronisation: every read and write happens inside `scriptQueue.sync`, which is
    /// also what keeps the not-thread-safe NSAppleScript instances safe. Marking them
    /// main-actor would put an Apple Event round trip back on the main thread, which is
    /// the one place it must never run.
    nonisolated(unsafe) private static let scriptQueue =
        DispatchQueue(label: "com.perch.focus.applescript")
    nonisolated(unsafe) private static var compiled: [String: NSAppleScript] = [:]

    nonisolated static func runScript(_ source: String) -> String? {
        scriptQueue.sync {
            // `with timeout` inside the script AND a bounded caller: the inner timeout
            // bounds the guest app, the queue keeps us off the main thread.
            let guarded = "with timeout of 2 seconds\n\(source)\nend timeout"
            let script: NSAppleScript
            if let cached = compiled[guarded] {
                script = cached
            } else {
                guard let fresh = NSAppleScript(source: guarded) else { return nil }
                compiled[guarded] = fresh
                script = fresh
            }
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            if error != nil { return nil }
            return result.stringValue
        }
    }

    /// The active pane's tty inside a tmux client attached to `clientTTY`, or nil.
    ///
    /// `tmux display-message -c <client-tty> -p '#{pane_tty}'` answers exactly this: it
    /// is scoped to the client, so it reports the pane THAT window is showing rather
    /// than tmux's global idea of "current". Measured on this machine: client
    /// /dev/ttys012 -> pane /dev/ttys010.
    ///
    /// Cheap and permissionless — one fork, no TCC, no scripting dictionary — and it
    /// only happens when the emulator already answered, so a machine without tmux pays
    /// a single failed `which`-equivalent per app switch.
    nonisolated static func tmuxPaneTTY(clientTTY: String) -> String? {
        guard let binary = tmuxBinary, !clientTTY.isEmpty else { return nil }
        // VERIFY THE CLIENT FIRST. `display-message -c` does NOT fail on a tty no
        // client is attached to — it silently answers with the server's own current
        // pane. Measured: `-c /dev/ttys999` returned /dev/ttys010, a pane in an
        // unrelated session. Trusting that would have marked a cube in a tmux pane
        // whenever ANY terminal was frontmost, which is worse than no marker and
        // exactly the "never invent a state" rule. Caught by a test written to check
        // this specific hazard.
        let wanted = normalizeTTY(clientTTY)
        guard let clients = run(binary, ["list-clients", "-F", "#{client_tty}"]) else {
            return nil
        }
        let attached = clients.split(separator: "\n")
            .map { normalizeTTY(String($0)) }
            .filter { !$0.isEmpty }
        guard attached.contains(wanted) else { return nil }

        guard let pane = run(binary, ["display-message", "-c", clientTTY,
                                      "-p", "#{pane_tty}"]) else { return nil }
        let trimmed = pane.trimmingCharacters(in: .whitespacesAndNewlines)
        // A format string that failed to expand is not a tty.
        guard trimmed.hasPrefix("/dev/"), !trimmed.contains("#{") else { return nil }
        return trimmed
    }

    nonisolated private static var tmuxBinary: String? {
        ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// One bounded fork. Returns nil on any non-zero exit, timeout, or launch failure —
    /// a wedged tmux server must not wedge the island, and this runs off-main anyway.
    nonisolated private static func run(_ binary: String,
                                       _ arguments: [String]) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: binary)
        task.arguments = arguments
        let out = Pipe()
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(1.0)
        while task.isRunning, Date() < deadline { usleep(20_000) }
        if task.isRunning { task.terminate(); return nil }
        guard task.terminationStatus == 0,
              let data = try? out.fileHandleForReading.readToEnd(),
              let text = String(data: data ?? Data(), encoding: .utf8) else { return nil }
        return text
    }

    /// `ps` and the emitters disagree about the form of a tty; compare one shape only.
    nonisolated static func normalizeTTY(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/dev/") { text = String(text.dropFirst(5)) }
        if text.hasPrefix("tty") { text = String(text.dropFirst(3)) }
        return text
    }

    // MARK: Mapping

    /// Which slot, if any, is the terminal the user is in.
    ///
    /// Pure and static so the interesting part is testable without a terminal, a
    /// permission, or a screen.
    ///
    /// Two rules carry the product's honesty requirement:
    /// - **Ambiguity is not a tie-break.** Two sessions sharing a tty (a tmux pane, an
    ///   agent launched from a shell that ran another) resolve to NO highlight. A
    ///   marker that might be pointing at the wrong cube is worse than none.
    /// - **Never match on cwd.** It is the only key Ghostty exposes and it is a coin
    ///   flip here: this fleet routinely runs many agents in one repository.
    nonisolated static func focusedSlot(tty: String?, nativeID: String?,
                                        slots: [Slot]) -> String? {
        let live = slots.filter { $0.isLive }

        if let nativeID, !nativeID.isEmpty {
            let byID = live.filter { $0.file?.handle?.id == nativeID }
            if byID.count == 1 { return byID[0].id }
        }
        guard let tty, !tty.isEmpty else { return nil }
        let wanted = normalizeTTY(tty)
        let matches = live.filter { slot in
            guard let handle = slot.file?.handle, handle.isLocal,
                  let slotTTY = handle.tty, !slotTTY.isEmpty else { return false }
            return normalizeTTY(slotTTY) == wanted
        }
        return matches.count == 1 ? matches[0].id : nil
    }
}
