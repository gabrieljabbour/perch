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
