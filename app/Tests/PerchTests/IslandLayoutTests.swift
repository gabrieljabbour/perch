import XCTest
@testable import Perch

/// The geometry invariants from `app/NOTES.md`, asserted headlessly.
///
/// `tools/perch-check` boots the real app and enumerates real displays, so it
/// cannot run on a locked console, on a contributor's machine, or in CI. Every
/// rule below is arithmetic, so it does not need any of that — these run against
/// synthetic screens in milliseconds.
///
/// The GOLDEN section is the refactor's oracle: those numbers were computed from
/// the original inline formulas in RailWindow (commit fb853df, before the
/// arithmetic moved to Geometry.swift). If IslandLayout ever disagrees with them,
/// the extraction changed behaviour, which it must not.
final class IslandLayoutTests: XCTestCase {
    // Approximations of this machine's three displays plus two edge cases.
    private static let laptop = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    private static let secondary = CGRect(x: 5168, y: -727, width: 1920, height: 1055)
    private static let ultrawide = CGRect(x: 0, y: 0, width: 3440, height: 1415)
    private static let tiny = CGRect(x: 0, y: 0, width: 800, height: 400)

    private static let screens = [laptop, secondary, ultrawide, tiny]

    private func layout(_ visible: CGRect, _ n: Int, library: Bool = false) -> IslandLayout {
        IslandLayout(visible: visible, slotCount: n, isLibrary: library)
    }

    private func assertRect(_ got: CGRect, _ want: (CGFloat, CGFloat, CGFloat, CGFloat),
                            _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let expected = CGRect(x: want.0, y: want.1, width: want.2, height: want.3)
        XCTAssertEqual(got.minX, expected.minX, accuracy: 0.01, "\(label).x", file: file, line: line)
        XCTAssertEqual(got.minY, expected.minY, accuracy: 0.01, "\(label).y", file: file, line: line)
        XCTAssertEqual(got.width, expected.width, accuracy: 0.01, "\(label).w", file: file, line: line)
        XCTAssertEqual(got.height, expected.height, accuracy: 0.01, "\(label).h", file: file, line: line)
    }

    // MARK: - Golden values (oracle: the pre-refactor formulas)

    func testMatchesPreRefactorGeometry() {
        let a = layout(Self.laptop, 3)
        XCTAssertEqual(a.anchorTop, 603, accuracy: 0.01)
        XCTAssertEqual(a.collapsedHeight, 126, accuracy: 0.01)
        XCTAssertEqual(a.expandedHeight, 278, accuracy: 0.01)
        assertRect(a.panelFrame, (1196, 289.2, 532, 317.8), "laptop/3 panel")
        assertRect(a.collapsedRect, (1692, 477, 36, 126), "laptop/3 collapsed")
        assertRect(a.expandedRect, (1416, 325, 312, 278), "laptop/3 expanded")

        let b = layout(Self.laptop, 8)
        assertRect(b.panelFrame, (1196, 225.6, 532, 456.4), "laptop/8 panel")
        assertRect(b.expandedRect, (1416, 274, 312, 404), "laptop/8 expanded")

        // Negative-origin display: the secondary screen sits above the main one, so
        // its y coordinates are negative. This is normal, not a bug.
        let c = layout(Self.secondary, 5)
        XCTAssertEqual(c.anchorTop, -106.5, accuracy: 0.01)
        assertRect(c.panelFrame, (6556, -512.7, 532, 410.2), "secondary/5 panel")
        assertRect(c.collapsedRect, (7052, -292.5, 36, 186), "secondary/5 collapsed")

        let d = layout(Self.ultrawide, 1)
        assertRect(d.expandedRect, (3128, 546.5, 312, 194), "ultrawide/1 expanded")

        let e = layout(Self.laptop, 4, library: true)
        assertRect(e.expandedRect, (1208, -22, 520, 640), "laptop/4 library expanded")
        assertRect(e.panelFrame, (1196, 8, 532, 614), "laptop/4 library panel")
    }

    // MARK: - Invariant 1: the panel owns geometry, welded to the right edge

    func testIslandAndPanelStayWeldedToTheRightEdge() {
        for screen in Self.screens {
            for n in 0...40 {
                let l = layout(screen, n)
                XCTAssertEqual(l.collapsedRect.maxX, screen.maxX, accuracy: 0.01,
                               "collapsed island must touch the bezel (n=\(n))")
                XCTAssertEqual(l.expandedRect.maxX, screen.maxX, accuracy: 0.01,
                               "expanded island must touch the bezel (n=\(n))")
                XCTAssertEqual(l.panelFrame.maxX, screen.maxX, accuracy: 0.01,
                               "panel must touch the bezel (n=\(n))")
            }
        }
    }

    /// The whole point of the static panel: its size depends on the fleet, never on
    /// hover. A panel that resized on hover moved NSHostingView's coordinate space
    /// mid-animation and pulled the island off the bezel.
    func testPanelSizeIsIndependentOfHover() {
        for screen in Self.screens {
            for n in 0...20 {
                let l = layout(screen, n)
                XCTAssertEqual(l.panelFrame.width,
                               IslandMetrics.libraryWidth + IslandMetrics.slackLeft,
                               accuracy: 0.01, "panel width is constant (n=\(n))")
            }
        }
    }

    // MARK: - Invariant 3: expansion never shrinks the island

    func testExpansionNeverShrinksTheIsland() {
        for screen in Self.screens {
            for n in 0...40 {
                let l = layout(screen, n)
                XCTAssertGreaterThanOrEqual(
                    l.expandedHeight, l.collapsedHeight + IslandMetrics.minGrow - 0.01,
                    "expansion must grow by at least minGrow (n=\(n))")
                XCTAssertGreaterThanOrEqual(l.expandedWidth, IslandMetrics.collapsedWidth,
                                            "expansion must not narrow (n=\(n))")
            }
        }
    }

    /// The specific regression: signal rows are denser than one tile per agent, so
    /// from 3 agents up the RAW expanded height is shorter than collapsed. Without
    /// the floor those pixels vanished from under the cursor — expand, un-hover,
    /// collapse, re-hover, at 4Hz.
    func testTheFloorIsLoadBearingAtTheCountsThatBrokeIt() {
        for n in 3...12 {
            let raw = min(IslandMetrics.unifiedCap, 152 + CGFloat(min(n, 6)) * 42)
            let collapsed = IslandMetrics.collapsedHeight(slotCount: n)
            let actual = IslandMetrics.panelHeight(slotCount: n, signalCount: 0, expanded: true)
            if raw < collapsed + IslandMetrics.minGrow {
                XCTAssertGreaterThan(actual, raw, "the floor must be doing work at n=\(n)")
            }
            XCTAssertGreaterThan(actual, collapsed, "expanded is taller than collapsed at n=\(n)")
        }
    }

    // MARK: - Invariant 4: the hover zone never shrinks

    /// The trigger must be monotonic: expanding can only ever grow it, or hovering
    /// moves the trigger out from under the cursor that caused the hover.
    func testHoverZoneOnlyEverGrows() {
        for screen in Self.screens {
            for n in 0...40 {
                for library in [false, true] {
                    let l = layout(screen, n, library: library)
                    let collapsed = l.hoverZone(expanded: false)
                    let expanded = l.hoverZone(expanded: true)
                    XCTAssertTrue(expanded.contains(collapsed.origin),
                                  "expanded zone must contain the collapsed one (n=\(n))")
                    XCTAssertGreaterThanOrEqual(expanded.width, collapsed.width - 0.01,
                                                "hover zone narrowed (n=\(n), library=\(library))")
                    XCTAssertGreaterThanOrEqual(expanded.height, collapsed.height - 0.01,
                                                "hover zone shortened (n=\(n), library=\(library))")
                }
            }
        }
    }

    /// The fixed point of the entire layout. Invariant 1.1 in BACKLOG will change
    /// this to a centre pin; when it does, this test is the one to update
    /// deliberately rather than the one to discover broken.
    func testTopRightCornerIsIdenticalInBothStates() {
        for screen in Self.screens {
            for n in 0...40 {
                let l = layout(screen, n)
                XCTAssertEqual(l.collapsedRect.maxY, l.expandedRect.maxY, accuracy: 0.01,
                               "top edge moved between states (n=\(n))")
                XCTAssertEqual(l.collapsedRect.maxX, l.expandedRect.maxX, accuracy: 0.01,
                               "right edge moved between states (n=\(n))")
            }
        }
    }

    // MARK: - Panel containment

    func testPanelNeverRunsOffTheBottomOfTheScreen() {
        for screen in Self.screens {
            for n in 0...40 {
                let l = layout(screen, n)
                XCTAssertGreaterThanOrEqual(l.panelFrame.minY, screen.minY,
                                            "panel below the screen (n=\(n))")
                XCTAssertGreaterThan(l.panelFrame.height, 0, "degenerate panel (n=\(n))")
            }
        }
    }

    /// Documents CURRENT behaviour rather than desired behaviour: the panel is
    /// clamped to the screen bottom but the island inside it is not, so a tall
    /// surface on a short screen hangs below the visible frame and gets clipped by
    /// the window. Real on a 1080p laptop with See All open (expanded.minY = -22).
    /// Left as-is deliberately — changing it is a geometry change, and geometry
    /// changes need the optical checker, not a unit test.
    func testKnownGap_tallSurfacesOverhangShortScreens() {
        let library = layout(Self.laptop, 4, library: true)
        XCTAssertLessThan(library.expandedRect.minY, Self.laptop.minY,
                          "if this starts passing, See All now fits — update the note")
        let crowded = layout(Self.tiny, 12)
        XCTAssertLessThan(crowded.expandedRect.minY, Self.tiny.minY)
    }
}
