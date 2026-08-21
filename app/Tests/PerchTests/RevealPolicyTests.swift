import XCTest
@testable import Perch

/// "Hide until I reach for it" — the timings, and the one rule that overrides them.
///
/// Shipped without tests earlier tonight because the logic lived inside a 15Hz polling
/// method next to animation calls, which is untestable by construction. It is a pure
/// decision now, so the behaviour the owner will actually feel can be pinned.
final class RevealPolicyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func decide(inside: Bool, attention: Bool = false, pinned: Bool = false,
                        revealedAt: Date? = nil, after: TimeInterval = 0,
                        on: Bool = true) -> RevealPolicy.Decision {
        RevealPolicy.decide(hideUntilHover: on, inside: inside,
                            attentionWaiting: attention, pinned: pinned,
                            revealedAt: revealedAt, now: t0.addingTimeInterval(after))
    }

    // MARK: The setting off must change nothing

    func testWithTheSettingOffTheIslandIsAlwaysVisibleAndFree() {
        for inside in [true, false] {
            let d = decide(inside: inside, on: false)
            XCTAssertEqual(d.alpha, 1, "the rail must not hide for someone who never asked")
            XCTAssertTrue(d.mayExpand, "and hover must behave exactly as it always did")
            XCTAssertNil(d.revealedAt)
        }
    }

    // MARK: Reveal now, expand a moment later

    func testEnteringRevealsImmediatelyButDoesNotExpandYet() {
        let d = decide(inside: true)
        XCTAssertEqual(d.alpha, 1, "reveal is immediate — the user is already looking there")
        XCTAssertFalse(d.mayExpand, "but brushing the edge must not throw the roster open")
        XCTAssertEqual(d.revealedAt, t0, "and the clock starts now")
    }

    func testItExpandsOnceTheCursorHasDwelled() {
        let justBefore = decide(inside: true, revealedAt: t0, after: RevealPolicy.dwell - 0.02)
        XCTAssertFalse(justBefore.mayExpand)
        let atDwell = decide(inside: true, revealedAt: t0, after: RevealPolicy.dwell)
        XCTAssertTrue(atDwell.mayExpand)
        XCTAssertEqual(atDwell.revealedAt, t0, "the clock must not restart on every poll")
    }

    func testLeavingHidesAgainAndForgetsTheClock() {
        let d = decide(inside: false, revealedAt: t0, after: 5)
        XCTAssertEqual(d.alpha, 0)
        XCTAssertFalse(d.mayExpand)
        XCTAssertNil(d.revealedAt, "or a later re-entry would expand instantly")
    }

    /// The dwell must stay longer than the collapse grace, or a cursor wobbling on the
    /// boundary can drive reveal → expand → collapse in a loop.
    func testTheDwellIsLongerThanTheCollapseGrace() {
        XCTAssertGreaterThan(RevealPolicy.dwell, 0.25)
    }

    // MARK: Attention overrides the setting entirely

    func testASessionWaitingOnTheUserIsNeverHidden() {
        let d = decide(inside: false, attention: true)
        XCTAssertEqual(d.alpha, 1, "hiding a debt is the one thing this app must not do")
        XCTAssertTrue(d.mayExpand, "and it may say so at once, without the dwell")
    }

    func testAPinnedSurfaceIsNeverHidden() {
        let d = decide(inside: false, pinned: true)
        XCTAssertEqual(d.alpha, 1, "the user is reading something")
        XCTAssertTrue(d.mayExpand)
    }

    func testAttentionArrivingWhileHiddenRevealsWithoutWaiting() {
        // Cursor far away, nothing pinned, then a session starts asking.
        let hidden = decide(inside: false)
        XCTAssertEqual(hidden.alpha, 0)
        let asking = decide(inside: false, attention: true, revealedAt: nil)
        XCTAssertEqual(asking.alpha, 1)
        XCTAssertTrue(asking.mayExpand, "no dwell for something that needs an answer")
    }

    // MARK: No flicker

    /// Polling at 15Hz means this runs ~15 times a second with the same inputs; the
    /// answer must be identical every time, or the panel animates on every tick.
    func testTheDecisionIsStableAcrossRepeatedPolls() {
        var previous: RevealPolicy.Decision?
        for tick in 0..<15 {
            let d = decide(inside: true, revealedAt: t0, after: 1 + Double(tick) / 15)
            if let previous { XCTAssertEqual(d, previous, "decision changed mid-dwell") }
            previous = d
        }
    }
}
