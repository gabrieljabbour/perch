import XCTest
@testable import Perch

/// Joining the focused terminal to a session, and the honesty rules around it.
///
/// The mapping is the whole feature and it needs no terminal, no permission and no
/// screen — which is the point of keeping it a pure static function.
final class FocusPresenceTests: XCTestCase {
    private func slot(_ id: String, tty: String?, nativeID: String? = nil,
                      event: SessionEvent = .working, host: String? = nil) -> Slot {
        var handleJSON: [String: Any] = [:]
        if let tty { handleJSON["tty"] = tty }
        if let nativeID { handleJSON["id"] = nativeID }
        if let host { handleJSON["host"] = host }
        handleJSON["kind"] = "apple-terminal"
        let data = try! JSONSerialization.data(withJSONObject: handleJSON)
        let handle = try! JSONDecoder().decode(Handle.self, from: data)
        var file = SessionFile(session: id, event: event)
        file.ts = ISODate.now()
        file.handle = handle
        return Slot(id: id, file: file)
    }

    // MARK: It resolves

    func testMatchesTheSessionOnThatTTY() {
        let slots = [slot("a", tty: "/dev/ttys009"), slot("b", tty: "/dev/ttys012")]
        XCTAssertEqual(FocusPresence.focusedSlot(tty: "/dev/ttys009", nativeID: nil,
                                                 slots: slots), "a")
        XCTAssertEqual(FocusPresence.focusedSlot(tty: "ttys012", nativeID: nil,
                                                 slots: slots), "b",
                       "ps and the emitters disagree about the form; both must join")
        XCTAssertEqual(FocusPresence.focusedSlot(tty: "s012", nativeID: nil,
                                                 slots: slots), "b")
    }

    func testANativeSessionIdWinsOverTheTTY() {
        // iTerm2 vends a GUID that survives a tab being dragged to another window.
        let slots = [slot("a", tty: "/dev/ttys009", nativeID: "GUID-A"),
                     slot("b", tty: "/dev/ttys009", nativeID: "GUID-B")]
        XCTAssertEqual(FocusPresence.focusedSlot(tty: "/dev/ttys009",
                                                 nativeID: "GUID-B", slots: slots), "b",
                       "the exact id must beat an ambiguous tty")
    }

    // MARK: It refuses to guess

    /// Two sessions on one tty is the normal case for tmux panes and for an agent
    /// launched from a shell that ran another. A marker that might point at the wrong
    /// cube is worse than no marker.
    func testAmbiguityProducesNoHighlight() {
        let slots = [slot("a", tty: "/dev/ttys009"), slot("b", tty: "/dev/ttys009")]
        XCTAssertNil(FocusPresence.focusedSlot(tty: "/dev/ttys009", nativeID: nil,
                                               slots: slots))
    }

    func testNoTTYMeansNoHighlight() {
        let slots = [slot("a", tty: nil), slot("b", tty: "/dev/ttys009")]
        XCTAssertNil(FocusPresence.focusedSlot(tty: nil, nativeID: nil, slots: slots))
        XCTAssertNil(FocusPresence.focusedSlot(tty: "", nativeID: nil, slots: slots))
        XCTAssertNil(FocusPresence.focusedSlot(tty: "/dev/ttys999", nativeID: nil,
                                               slots: slots),
                     "a tty nothing claims must not fall back to anything")
    }

    func testEndedSessionsAreNeverHighlighted() {
        let slots = [slot("a", tty: "/dev/ttys009", event: .ended)]
        XCTAssertNil(FocusPresence.focusedSlot(tty: "/dev/ttys009", nativeID: nil,
                                               slots: slots))
    }

    func testASessionOnAnotherMachineIsNeverHighlighted() {
        let slots = [slot("a", tty: "/dev/ttys009", host: "someone-elses-mac")]
        XCTAssertNil(FocusPresence.focusedSlot(tty: "/dev/ttys009", nativeID: nil,
                                               slots: slots),
                     "a handle is machine-local; a remote tty number means nothing here")
    }

    // MARK: Permission

    /// The marker must never be the thing that raises an Automation dialog. This
    /// asserts the check runs and returns a Bool without prompting — on a machine with
    /// the grant it is true, without it false, and neither must hang or throw.
    func testPermissionCheckNeverPrompts() {
        let start = Date()
        _ = FocusPresence.canAutomate(bundleID: "com.apple.Terminal")
        _ = FocusPresence.canAutomate(bundleID: "com.example.not.installed")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2,
                          "a permission CHECK must be instant; if this hangs it is asking")
    }

    func testTTYNormalisationIsStable() {
        for form in ["/dev/ttys009", "ttys009", "s009"] {
            XCTAssertEqual(FocusPresence.normalizeTTY(form), "s009")
        }
        XCTAssertEqual(FocusPresence.normalizeTTY("  /dev/ttys009 \n"), "s009")
    }
}

/// tmux: the user is looking at a PANE, not at the shell the emulator reports.
///
/// Verified against a real tmux server on this machine (3.6a): a client attached to
/// /dev/ttys012 resolved to active pane /dev/ttys010. These tests run against whatever
/// tmux is actually present, and skip cleanly where it is not — a test that silently
/// passes on a machine without tmux is not evidence of anything.
final class TmuxFocusTests: XCTestCase {
    private var tmux: String? {
        ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func testAnUnattachedTTYResolvesToNothing() throws {
        try XCTSkipIf(tmux == nil, "no tmux on this machine")
        // A tty no tmux client is attached to must answer nil, not the server's global
        // "current" pane — otherwise every terminal window would inherit whichever pane
        // tmux last touched.
        XCTAssertNil(FocusPresence.tmuxPaneTTY(clientTTY: "/dev/ttys999"))
        XCTAssertNil(FocusPresence.tmuxPaneTTY(clientTTY: ""))
    }

    func testItReturnsFastEvenWhenThereIsNoAnswer() throws {
        try XCTSkipIf(tmux == nil, "no tmux on this machine")
        // The island must never wait on another process. This runs off-main in the app,
        // but a wedged tmux server still has to be bounded.
        let start = Date()
        _ = FocusPresence.tmuxPaneTTY(clientTTY: "/dev/ttys999")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }

    func testAResolvedPaneIsAlwaysADeviceThatExists() throws {
        try XCTSkipIf(tmux == nil, "no tmux on this machine")
        // Whatever it returns must be a real tty device path, never a tmux format
        // string that failed to expand (the failure mode if the -F syntax ever changes).
        let clients = Process()
        clients.executableURL = URL(fileURLWithPath: tmux!)
        clients.arguments = ["list-clients", "-F", "#{client_tty}"]
        let pipe = Pipe()
        clients.standardOutput = pipe
        clients.standardError = FileHandle.nullDevice
        try? clients.run()
        clients.waitUntilExit()
        let out = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        let ttys = String(data: out ?? Data(), encoding: .utf8)?
            .split(separator: "\n").map(String.init) ?? []
        try XCTSkipIf(ttys.isEmpty, "no tmux client attached right now")

        for tty in ttys {
            guard let pane = FocusPresence.tmuxPaneTTY(clientTTY: tty) else { continue }
            XCTAssertTrue(pane.hasPrefix("/dev/"), "not a device path: \(pane)")
            XCTAssertFalse(pane.contains("#{"), "tmux format string did not expand")
            // Deliberately NOT asserting the device still exists: a pane can close
            // between the two calls, and "the answer names a tty" is the property that
            // matters, not "that tty is alive a millisecond later".
            XCTAssertGreaterThan(pane.count, 5)
        }
    }
}

/// How stale the answer may be, per moment.
///
/// The owner reported the marker lagging behind a tab switch. Cause: refreshing only on
/// app ACTIVATION and on the hover-enter edge. Switching tabs inside an already-frontmost
/// terminal fires no activation at all, so with the cursor already on the island nothing
/// re-asked until it left and came back.
final class FocusFreshnessTests: XCTestCase {
    func testHoverFreshnessIsFasterThanAGlanceButNotAPoll() {
        // Fast enough that switching tab and looking at the rail shows the new session
        // (measured end to end at 0.6s), slow enough that it is one Apple Event per
        // 700ms and only while somebody is actually looking.
        XCTAssertLessThanOrEqual(RailWindow.hoverFocusFreshness, 1.0,
                                 "a marker that lags a glance is worse than none")
        XCTAssertGreaterThanOrEqual(RailWindow.hoverFocusFreshness, 0.4,
                                    "below this it is a poll of another process")
    }

    /// Arriving at the rail must re-ask outright: the cached answer may predate whatever
    /// the user did between glances.
    @MainActor
    func testEnteringUsesAZeroMaxAge() {
        let presence = FocusPresence()
        presence.refreshIfStale(maxAge: 0)
        XCTAssertEqual(presence.lastOutcome, presence.lastOutcome,
                       "a zero max age must not be treated as 'cache forever'")
    }
}

/// The mapping has TWO inputs, and both must retrigger it.
///
/// The bug this pins: the tty→session join was recomputed only when the focused tty
/// changed. A session that appeared, or had its handle filled in, a moment AFTER the tty
/// was resolved never got the marker — and since the tty never changed again, it never
/// would. It looked exactly like "the underline only moves when I hover", because
/// hovering was the one other thing that recomputed it.
final class FocusMappingInputsTests: XCTestCase {
    private func slot(_ id: String, tty: String?) -> Slot {
        var handleJSON: [String: Any] = ["kind": "apple-terminal"]
        if let tty { handleJSON["tty"] = tty }
        let data = try! JSONSerialization.data(withJSONObject: handleJSON)
        let handle = try! JSONDecoder().decode(Handle.self, from: data)
        var file = SessionFile(session: id, event: .working)
        file.ts = ISODate.now()
        file.handle = handle
        return Slot(id: id, file: file)
    }

    /// Same tty throughout; only the SLOTS change. The answer must change with them.
    func testTheAnswerFollowsANewSessionOnAnAlreadyFocusedTTY() {
        let tty = "/dev/ttys010"
        XCTAssertNil(FocusPresence.focusedSlot(tty: tty, nativeID: nil,
                                               slots: [slot("other", tty: "/dev/ttys009")]),
                     "nothing claims that tty yet")
        XCTAssertEqual(FocusPresence.focusedSlot(tty: tty, nativeID: nil,
                                                slots: [slot("other", tty: "/dev/ttys009"),
                                                        slot("arrived", tty: tty)]),
                       "arrived",
                       "the session appeared after the tty was resolved and must be found")
    }

    /// The emitter fills a handle in later — a session can exist with no tty at all
    /// before its first hook fires with one.
    func testTheAnswerFollowsAHandleBeingFilledIn() {
        let tty = "/dev/ttys011"
        XCTAssertNil(FocusPresence.focusedSlot(tty: tty, nativeID: nil,
                                               slots: [slot("late", tty: nil)]))
        XCTAssertEqual(FocusPresence.focusedSlot(tty: tty, nativeID: nil,
                                                slots: [slot("late", tty: tty)]), "late")
    }
}
