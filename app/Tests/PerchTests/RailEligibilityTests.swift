import XCTest
@testable import Perch

/// The rail's visibility rules, exercised directly against
/// `SessionHistoryStore.isRailEligible` so no registry scan, timer, or real
/// preference file is involved.
///
/// Two rules are guarded here:
///   * "Remove from rail" declutters but never mutes — a hidden session that later
///     needs the user comes back (otherwise the verb hides a debt).
///   * A calm session whose terminal process is still alive stays on the rail past
///     the 24h age-off; a calm session with no honest handle does not.
@MainActor
final class RailEligibilityTests: XCTestCase {
    private func record(event: SessionEvent,
                        pinned: Bool = false,
                        lastActivity: Date = Date(),
                        handle: Handle? = nil,
                        id: String = "s-1") -> SessionRecord {
        var file = SessionFile(session: id, agent: "claude-code", project: "p",
                               cwd: "/tmp", ts: ISODate.from(lastActivity), event: event)
        file.handle = handle
        let history = HistoricalSession(
            id: id, source: .claude, project: "p", cwd: "/tmp", summary: "s",
            lastActivity: lastActivity, transcriptPath: "", transcriptModifiedAt: lastActivity,
            resumable: false
        )
        return SessionRecord(history: history, liveSlot: Slot(id: id, file: file), pinned: pinned)
    }

    /// Handle has a custom decoder and therefore no memberwise init: build it the
    /// way the registry does.
    private func handle(pid: Int32) throws -> Handle {
        try JSONDecoder().decode(
            Handle.self,
            from: Data("{\"kind\":\"tty\",\"pid\":\(pid),\"confidence\":\"reported\"}".utf8)
        )
    }

    private func eligible(_ r: SessionRecord, hidden: Bool, now: Date = Date()) -> Bool {
        SessionHistoryStore.isRailEligible(r, hidden: hidden, now: now)
    }

    func testHiddenCalmSessionLeavesTheRail() {
        XCTAssertFalse(eligible(record(event: .idle), hidden: true))
        XCTAssertFalse(eligible(record(event: .done), hidden: true))
    }

    func testHiddenSessionReturnsWhenItNeedsTheUser() {
        // The regression this file exists for: hiding was permanent, so a session
        // hidden while calm could ask a question that never became visible again.
        for event in [SessionEvent.needsInput, .blocked, .failed] {
            XCTAssertTrue(eligible(record(event: event), hidden: true),
                          "\(event) must revoke a hide — a hidden debt is invisible forever")
        }
    }

    func testHiddenBeatsPinAndWorkWhileCalm() {
        // Hiding is the user's explicit choice: only attention overrides it, not a pin
        // and not ordinary work.
        XCTAssertFalse(eligible(record(event: .idle, pinned: true), hidden: true))
        XCTAssertFalse(eligible(record(event: .working), hidden: true))
    }

    func testCalmSessionWithLiveTerminalSurvivesAgeOff() throws {
        let old = Date().addingTimeInterval(-48 * 3600)
        let alive = try handle(pid: ProcessInfo.processInfo.processIdentifier)
        XCTAssertTrue(eligible(record(event: .idle, lastActivity: old, handle: alive), hidden: false),
                      "an open terminal is honest life; it must not age off")
    }

    func testCalmSessionWithoutHandleStillAgesOff() {
        let old = Date().addingTimeInterval(-48 * 3600)
        XCTAssertFalse(eligible(record(event: .idle, lastActivity: old), hidden: false),
                       "with no handle we cannot prove the terminal is open")
        XCTAssertTrue(eligible(record(event: .idle, lastActivity: Date()), hidden: false))
    }

    // MARK: Pin ordering

    /// "Pin to top" means the cube moves to the top, and everything keyed to that
    /// cube moves with it: the rail column, the aligned overview rows, and hover
    /// targeting all consume this one array. Reversal of the M-APP-8 disposition,
    /// on the owner's report that the control did not do what it says.
    func testPinnedRecordsSortToTheTop() {
        let now = Date()
        let ids = ["a", "b", "c", "d"]
        let slots = ids.map { Slot(id: $0, file: SessionFile(session: $0, agent: "claude-code",
                                                             project: "p", cwd: "/tmp",
                                                             ts: ISODate.from(now), event: .working)) }
        let records = ids.map { id in
            record(event: .working, pinned: id == "c", id: id)
        }
        let order = SessionHistoryStore.railOrder(records, liveSlots: slots)
        XCTAssertEqual(order.map(\.id), ["c", "a", "b", "d"],
                       "the pinned cube leads; the rest keep their stable live order")
    }

    /// A pin lifts ONE cube out and leaves the rest where they were — it must not
    /// reshuffle the fleet, or every other cube loses its spatial identity too.
    func testUnpinnedCubesKeepTheirRelativeOrder() {
        let now = Date()
        let ids = ["a", "b", "c", "d", "e"]
        let slots = ids.map { Slot(id: $0, file: SessionFile(session: $0, agent: "codex",
                                                             project: "p", cwd: "/tmp",
                                                             ts: ISODate.from(now), event: .working)) }
        let records = ids.map { id in
            record(event: .working, pinned: id == "d" || id == "b", id: id)
        }
        let order = SessionHistoryStore.railOrder(records, liveSlots: slots).map(\.id)
        XCTAssertEqual(order, ["b", "d", "a", "c", "e"])
        XCTAssertEqual(order.filter { !["b", "d"].contains($0) }, ["a", "c", "e"],
                       "unpinned cubes keep their appended order")
    }

    func testUnchangedRulesForPinsAndWork() {
        let old = Date().addingTimeInterval(-48 * 3600)
        XCTAssertTrue(eligible(record(event: .idle, pinned: true, lastActivity: old), hidden: false))
        XCTAssertTrue(eligible(record(event: .working, lastActivity: old), hidden: false))
        XCTAssertTrue(eligible(record(event: .needsInput, lastActivity: old), hidden: false))
    }
}
