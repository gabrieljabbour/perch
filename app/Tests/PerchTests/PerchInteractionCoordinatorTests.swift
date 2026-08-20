import XCTest
@testable import Perch

final class PerchInteractionCoordinatorTests: XCTestCase {
    typealias Coordinator = PerchInteractionCoordinator

    func testHoverIsTransientUntilPinned() {
        XCTAssertEqual(next(.collapsed, .hoverEntered), .transientOverview)
        XCTAssertEqual(next(.transientOverview, .hoverLeft), .collapsed)
        XCTAssertEqual(next(.transientOverview, .pin), .pinnedOverview)
        XCTAssertEqual(next(.pinnedOverview, .hoverLeft), .pinnedOverview)
    }

    func testSelectionPinsDetailFromEveryBrowsableState() {
        let sessionID = "session-a"
        let expected = Coordinator.State.pinnedDetail(sessionID)

        XCTAssertEqual(next(.collapsed, .select(sessionID)), expected)
        XCTAssertEqual(next(.transientOverview, .select(sessionID)), expected)
        XCTAssertEqual(next(.pinnedOverview, .select(sessionID)), expected)
        XCTAssertEqual(next(.pinnedDetail("session-b"), .select(sessionID)), expected)
    }

    func testDetailRenameRoundTripKeepsSessionIdentity() {
        let detail = Coordinator.State.pinnedDetail("session-a")
        let rename = Coordinator.State.rename("session-a")

        XCTAssertEqual(next(detail, .beginRename), rename)
        XCTAssertEqual(next(rename, .cancelRename), detail)
        XCTAssertEqual(next(rename, .finishRename), detail)
        XCTAssertEqual(next(rename, .back), detail)
        XCTAssertEqual(next(detail, .back), .pinnedOverview)
    }

    func testRenameRejectsSelectionAndUnrelatedActions() {
        let rename = Coordinator.State.rename("session-a")

        XCTAssertNil(next(rename, .select("session-b")))
        XCTAssertNil(next(rename, .pin))
        XCTAssertNil(next(.pinnedOverview, .beginRename))
        XCTAssertNil(next(.collapsed, .back))
    }

    func testEscapeCancelsRenameThenClosesSurface() {
        let detail = Coordinator.State.pinnedDetail("session-a")

        XCTAssertEqual(next(.rename("session-a"), .escape), detail)
        XCTAssertEqual(next(detail, .escape), .collapsed)
        XCTAssertEqual(next(.pinnedOverview, .escape), .collapsed)
        XCTAssertEqual(next(.transientOverview, .escape), .collapsed)
        XCTAssertEqual(next(.collapsed, .escape), .collapsed)
    }

    func testCollapseIsLegalAndIdempotentFromEveryState() {
        let states: [Coordinator.State] = [
            .collapsed,
            .transientOverview,
            .pinnedOverview,
            .pinnedDetail("session-a"),
            .rename("session-a"),
            .library,
            .libraryDetail("session-a"),
            .libraryRename("session-a"),
        ]

        for state in states {
            XCTAssertEqual(next(state, .collapse), .collapsed)
        }
    }

    func testLibraryNavigationKeepsItsOwnBackStack() {
        XCTAssertEqual(next(.pinnedOverview, .showLibrary), .library)
        XCTAssertEqual(next(.library, .select("saved-a")), .libraryDetail("saved-a"))
        XCTAssertEqual(next(.libraryDetail("saved-a"), .beginRename), .libraryRename("saved-a"))
        XCTAssertEqual(next(.libraryRename("saved-a"), .finishRename), .libraryDetail("saved-a"))
        XCTAssertEqual(next(.libraryDetail("saved-a"), .back), .library)
        XCTAssertEqual(next(.library, .back), .pinnedOverview)
    }

    func testStateProjectionsExposeOnlyPinnedSelection() {
        XCTAssertFalse(Coordinator.State.transientOverview.isPinned)
        XCTAssertTrue(Coordinator.State.pinnedOverview.isPinned)
        XCTAssertEqual(Coordinator.State.pinnedDetail("session-a").selectedSessionID, "session-a")
        XCTAssertEqual(Coordinator.State.rename("session-a").selectedSessionID, "session-a")
        XCTAssertNil(Coordinator.State.pinnedOverview.selectedSessionID)
    }

    func testCoordinatorRejectsIllegalEventsWithoutChangingState() async {
        await MainActor.run {
            let coordinator = Coordinator()

            XCTAssertFalse(coordinator.beginRename())
            XCTAssertEqual(coordinator.state, .collapsed)
            XCTAssertTrue(coordinator.hoverEntered())
            XCTAssertEqual(coordinator.state, .transientOverview)
            XCTAssertTrue(coordinator.select("session-a"))
            XCTAssertEqual(coordinator.state, .pinnedDetail("session-a"))
        }
    }

    // MARK: First-run greeting

    func testWelcomeIsPinnedAndHoverCannotDismissIt() {
        let welcome = Coordinator.State.welcome

        XCTAssertTrue(welcome.isPinned)
        XCTAssertNil(welcome.selectedSessionID)
        XCTAssertEqual(next(.welcome, .hoverEntered), welcome)
        XCTAssertEqual(next(.welcome, .hoverLeft), welcome)
    }

    func testWelcomeCanBeEnteredFromAnyState() {
        let states: [Coordinator.State] = [
            .collapsed,
            .transientOverview,
            .pinnedOverview,
            .pinnedDetail("session-a"),
            .rename("session-a"),
            .library,
            .libraryDetail("session-a"),
            .libraryRename("session-a"),
            .welcome,
        ]

        for state in states {
            XCTAssertEqual(next(state, .showWelcome), .welcome, "\(state)")
        }
    }

    func testWelcomeExits() {
        // "Got it" is the ordinary collapse event — no dedicated dismiss event.
        XCTAssertEqual(next(.welcome, .collapse), .collapsed)
        XCTAssertEqual(next(.welcome, .escape), .collapsed)
        XCTAssertEqual(next(.welcome, .select("session-a")), .pinnedDetail("session-a"))
        XCTAssertEqual(next(.welcome, .pin), .pinnedOverview)
    }

    func testHoverStillCannotUnpinWelcome() async {
        await MainActor.run {
            let coordinator = Coordinator()

            XCTAssertTrue(coordinator.showWelcome())
            XCTAssertEqual(coordinator.state, .welcome)
            coordinator.hoverLeft()
            XCTAssertEqual(coordinator.state, .welcome)
            coordinator.hoverEntered()
            XCTAssertEqual(coordinator.state, .welcome)
        }
    }

    private func next(_ state: Coordinator.State, _ event: Coordinator.Event) -> Coordinator.State? {
        Coordinator.nextState(from: state, event: event)
    }
}
