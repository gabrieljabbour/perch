import XCTest
import SwiftUI
@testable import Perch

/// End-to-end sizing: the REAL views, measured at the width the island really gives
/// them, resolved through the REAL layout, on the displays people actually own.
///
/// The bug this file exists for: a session card's envelope was
/// `panelHeight(slotCount:)` — the height of the *overview* for the current fleet —
/// so with one or two cubes on the rail a 222-252pt card was handed 174-216pt and
/// lost its bottom rows, including Open session. It reproduced on every machine; the
/// developer's rail simply always had enough cubes to hide it. Nothing here needs a
/// screen, so it runs on a locked console and on a contributor's laptop.
final class SurfaceFitTests: XCTestCase {
    /// visibleFrame as reported with the menu bar and a bottom Dock removed.
    private static let displays: [(String, CGRect)] = [
        ("16in MBP", CGRect(x: 0, y: 74, width: 1728, height: 1006)),
        ("14in MBP", CGRect(x: 0, y: 74, width: 1512, height: 871)),
        ("13in MBA", CGRect(x: 0, y: 74, width: 1470, height: 845)),
        ("13in MBA scaled", CGRect(x: 0, y: 74, width: 1280, height: 701)),
        ("1080p external", CGRect(x: 0, y: 74, width: 1920, height: 981)),
    ]

    private func card(summary: String, renaming: Bool = false,
                      message: String? = nil) -> SurfaceMeasure.DetailInput {
        var file = SessionFile(session: "s1", event: .needsInput)
        file.agent = "claude-code"
        file.project = "perch"
        file.cwd = "/Users/someone/Library/Mobile Documents/com~apple~CloudDocs/Desktop/codeProjects/perch"
        file.ts = ISODate.from(Date(timeIntervalSince1970: 1_700_000_000))
        file.summary = summary
        file.attention = Attention(priority: .high, kind: .question)
        return .init(slot: Slot(id: "s1", file: file), nativeTitle: nil,
                     now: Date(timeIntervalSince1970: 1_700_000_060),
                     isRenaming: renaming, historicalClosed: false, resumable: true,
                     pinnedSession: false, actionMessage: message)
    }

    private static let summaries: [(String, String)] = [
        ("one line", "Ran the tests."),
        ("typical", "Refactoring the session store guards and re-running the adapter "
            + "suite before the next commit."),
        ("long", "Investigating why the watcher retires Amplifier sessions during "
            + "large-output turns; comparing the tail window against the real record "
            + "size and adding a per-path state cache so the tile stops flapping."),
    ]

    // MARK: The regression

    /// A card is never clipped, at any fleet size, on any display. n = 1 and n = 2
    /// are the values that were broken — a brand-new user with one session open.
    @MainActor
    func testCardsAreNeverClippedAtAnyFleetSize() {
        for (label, summary) in Self.summaries {
            for renaming in [false, true] {
                let needed = SurfaceMeasure.detailIslandHeight(
                    card(summary: summary, renaming: renaming))
                for (display, visible) in Self.displays {
                    for n in 0...12 {
                        let l = IslandLayout(visible: visible, slotCount: n,
                                            surface: .detail, contentHeight: needed)
                        let context = "\(label)/renaming=\(renaming) on \(display) n=\(n) "
                            + "(needs \(needed)pt, got \(l.expandedHeight)pt)"
                        XCTAssertEqual(l.expandedHeight, needed, accuracy: 0.01,
                                       "card was not given its content height: \(context)")
                        XCTAssertFalse(l.isHeightLimitedByScreen,
                                       "a session card should fit any real display: \(context)")
                        XCTAssertGreaterThanOrEqual(l.expandedRect.minY, visible.minY - 0.01,
                                                    "card hangs below the screen: \(context)")
                    }
                }
            }
        }
    }

    /// The specific numbers from the diagnosis, kept as an oracle: if a card ever
    /// again gets less than it needs at n = 1, this is the test that says so.
    @MainActor
    func testTheOldFleetDerivedEnvelopeWouldStillHaveClipped() {
        let needed = SurfaceMeasure.detailIslandHeight(card(summary: Self.summaries[1].1))
        let oldEnvelope = IslandMetrics.panelHeight(slotCount: 1, signalCount: 1,
                                                   expanded: true)
        XCTAssertLessThan(oldEnvelope, needed,
            "the old fleet-derived envelope (\(oldEnvelope)pt) was smaller than the "
            + "card's content (\(needed)pt) — that was the bug. If this ever reverses, "
            + "the measurement has probably stopped constraining the width.")

        let now = IslandLayout(visible: Self.displays[2].1, slotCount: 1,
                               surface: .detail, contentHeight: needed)
        XCTAssertEqual(now.expandedHeight, needed, accuracy: 0.01)
    }

    /// A focus/resume result message adds a row to the card, so the card must grow —
    /// this is the class of change a constant cannot follow.
    @MainActor
    func testCardGrowsWhenItGainsAnActionMessage() {
        let plain = SurfaceMeasure.detailIslandHeight(card(summary: Self.summaries[0].1))
        let withMessage = SurfaceMeasure.detailIslandHeight(
            card(summary: Self.summaries[0].1,
                 message: "Could not find that terminal window; copied the path instead."))
        XCTAssertGreaterThan(withMessage, plain,
                             "an extra row must change the measured height")
    }

    // MARK: Surfaces that the screen may legitimately cap

    /// See All asks for a fixed browsing height, so on a short screen it is capped —
    /// and when it is capped it must say so, because that is what turns the
    /// scroll affordance on instead of dropping rows.
    func testSeeAllIsCappedHonestlyOnShortScreens() {
        for (display, visible) in Self.displays {
            let l = IslandLayout(visible: visible, slotCount: 4, surface: .library)
            XCTAssertGreaterThanOrEqual(l.expandedRect.minY, visible.minY - 0.01,
                                        "See All hangs off \(display)")
            XCTAssertEqual(l.isHeightLimitedByScreen,
                           l.expandedHeight < IslandMetrics.libraryHeight - 0.01,
                           "capped-ness and height must agree on \(display)")
        }
    }
}

/// The island must act on the FIRST click. AppKit spends a click on an inactive
/// window activating it, and Perch's panel is a nonactivating panel that never
/// becomes active, so that click was spent on nothing — every cube, row and button
/// needed two clicks. `tools/perch-check`'s `first-click` scenario proves it end to
/// end with a real click; this proves the override is still present, on any machine,
/// with no Accessibility trust needed.
final class FirstMouseTests: XCTestCase {
    @MainActor
    func testTheHostingViewAcceptsTheFirstMouse() {
        let host = FirstMouseHostingView(rootView: Text("probe"))
        XCTAssertTrue(host.acceptsFirstMouse(for: nil),
                      "the island would need two clicks again")
        XCTAssertFalse(NSHostingView(rootView: Text("probe")).acceptsFirstMouse(for: nil),
                       "if AppKit's default changed, this fix may be redundant — "
                       + "verify with tools/perch-check first-click before removing it")
    }
}
