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
            Task { @MainActor [weak self] in self?.refresh(force: true) }
        }
        cancellables.append(token)
        refresh(force: true)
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

    nonisolated static func runScript(_ source: String) -> String? {
        // `with timeout` inside the script AND a short NSAppleScript run: the inner
        // timeout bounds the guest app, the outer thread bounds us.
        let guarded = "with timeout of 2 seconds\n\(source)\nend timeout"
        guard let script = NSAppleScript(source: guarded) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.stringValue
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
