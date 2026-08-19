import XCTest
@testable import Perch

final class SessionOverviewPresentationTests: XCTestCase {
    func testSectionsUseProductOrderAndPreserveSlotOrderWithinGroups() {
        let slots = [
            slot("ready-a", event: .idle),
            slot("needs-a", event: .needsInput, kind: .question),
            slot("problem-a", event: .failed),
            slot("working-a", event: .working),
            slot("needs-b", event: .needsInput, kind: .confirm),
            slot("done-a", event: .done),
            slot("inactive-a", event: .ended),
            Slot(id: "preserved-gap"),
        ]

        let sections = SessionOverviewPresentation.sections(for: slots)

        XCTAssertEqual(
            sections.map(\.group),
            [.needsYou, .problem, .working, .ready, .done, .inactive]
        )
        XCTAssertEqual(sections[0].rows.map(\.id), ["needs-a", "needs-b"])
        XCTAssertFalse(sections.flatMap(\.rows).contains { $0.id == "preserved-gap" })
    }

    func testEmptyAndGapOnlyInputsProduceNoSections() {
        XCTAssertTrue(SessionOverviewPresentation.sections(for: []).isEmpty)
        XCTAssertTrue(
            SessionOverviewPresentation.sections(for: [Slot(id: "gap-a"), Slot(id: "gap-b")]).isEmpty
        )
    }

    func testNativeTitlesFollowTheirSessionRows() {
        let slot = slot("named", event: .working)
        let sections = SessionOverviewPresentation.sections(
            for: [slot],
            nativeTitles: ["named": "Improve session naming"]
        )
        XCTAssertEqual(sections.first?.rows.first?.nativeTitle, "Improve session naming")
    }

    func testAlignedRowsPreserveRailOrderAndStatusLensOnlyChangesEmphasis() {
        let slots = [
            slot("ready", event: .idle),
            slot("working", event: .working),
            slot("needs", event: .needsInput, kind: .question),
        ]
        let rows = SessionOverviewPresentation.rows(for: slots)

        XCTAssertEqual(rows.map(\.id), ["ready", "working", "needs"])
        XCTAssertEqual(rows.filter { SessionStatusLens.working.matches($0.displayState) }.map(\.id),
                       ["working"])
        XCTAssertEqual(rows.filter { SessionStatusLens.needsYou.matches($0.displayState) }.map(\.id),
                       ["needs"])
        XCTAssertEqual(rows.map(\.id), ["ready", "working", "needs"])
    }

    func testPinnedAndRecentlyClosedHaveDedicatedPlacement() {
        let slots = [slot("ready", event: .idle), slot("pinned", event: .ended),
                     slot("recent", event: .ended)]
        let sections = SessionOverviewPresentation.sections(
            for: slots, pinnedIDs: ["pinned"], recentlyClosedIDs: ["recent"]
        )
        XCTAssertEqual(sections.map(\.group), [.pinned, .ready, .recentlyClosed])
        XCTAssertEqual(sections[0].rows.map(\.id), ["pinned"])
        XCTAssertEqual(sections[2].rows.map(\.id), ["recent"])
    }

    private func slot(
        _ id: String,
        event: SessionEvent,
        kind: AttentionKind = .confirm
    ) -> Slot {
        let attention = event == .needsInput
            ? Attention(priority: .med, kind: kind)
            : nil
        let file = SessionFile(
            session: id,
            project: id,
            cwd: "/tmp/\(id)",
            ts: ISODate.now(),
            event: event,
            attention: attention
        )
        return Slot(id: id, file: file)
    }
}
