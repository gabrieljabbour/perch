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

    /// Real laptop and external displays, as `visibleFrame` would report them —
    /// menu bar removed, Dock at the bottom where a default install puts it. These
    /// are the machines the app actually shipped onto, and every one of them clipped
    /// See All before surfaces were clamped to the screen.
    private static let realWorldScreens: [(String, CGRect)] = [
        ("16in MBP, dock", CGRect(x: 0, y: 74, width: 1728, height: 1006)),
        ("14in MBP, dock", CGRect(x: 0, y: 74, width: 1512, height: 871)),
        ("13in MBA, dock", CGRect(x: 0, y: 74, width: 1470, height: 845)),
        ("13in MBA scaled 1280x800", CGRect(x: 0, y: 74, width: 1280, height: 701)),
        ("1080p external, dock", CGRect(x: 0, y: 74, width: 1920, height: 981)),
        ("1200p external", CGRect(x: 0, y: 74, width: 1920, height: 1101)),
        ("ultrawide", CGRect(x: 0, y: 74, width: 3440, height: 1341)),
    ]

    private func layout(_ visible: CGRect, _ n: Int, library: Bool = false) -> IslandLayout {
        IslandLayout(visible: visible, slotCount: n,
                     surface: library ? .library : .overview)
    }

    private func layout(_ visible: CGRect, _ n: Int, _ surface: IslandSurface,
                        content: CGFloat? = nil) -> IslandLayout {
        IslandLayout(visible: visible, slotCount: n, surface: surface, contentHeight: content)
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

        // See All, DELIBERATELY CHANGED from the pre-refactor numbers
        // (expandedRect.minY was -22: 22pt of the browsing list hung below the
        // screen and the window cropped it). The surface now rises above the
        // collapsed anchor by exactly the overflow, so the same 640pt fits with its
        // bottom edge on the bottom margin. Explicit surfaces are allowed to move
        // their top edge; the hover overview is not.
        let e = layout(Self.laptop, 4, library: true)
        assertRect(e.expandedRect, (1208, 8, 520, 640), "laptop/4 library expanded")
        assertRect(e.panelFrame, (1196, 0, 532, 652), "laptop/4 library panel")
        XCTAssertEqual(e.surfaceTop, 648, accuracy: 0.01, "library rose by its overflow")
        XCTAssertEqual(e.anchorTop, 618, accuracy: 0.01, "the collapsed anchor did not move")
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

    /// Scoped to screens that can hold the grown island. The screen cap wins when it
    /// has to — a fleet whose rail is already taller than the display cannot grow by
    /// minGrow, and pretending otherwise is what pushed content off the bottom edge.
    /// The cap is not silent: `isHeightLimitedByScreen` is true and the surface
    /// scrolls.
    func testExpansionNeverShrinksTheIsland() {
        for screen in Self.screens {
            for n in 0...40 {
                let l = layout(screen, n)
                let wanted = l.collapsedHeight + IslandMetrics.minGrow
                if wanted <= l.maxSurfaceHeight {
                    XCTAssertGreaterThanOrEqual(
                        l.expandedHeight, wanted - 0.01,
                        "expansion must grow by at least minGrow (n=\(n))")
                } else {
                    XCTAssertTrue(l.isHeightLimitedByScreen,
                                  "a screen-limited surface must say so (n=\(n))")
                    XCTAssertEqual(l.expandedHeight, l.maxSurfaceHeight, accuracy: 0.01,
                                   "screen-limited height must be exactly the cap (n=\(n))")
                }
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

    // MARK: - Containment: nothing hangs off the screen, on any display
    //
    // This replaces `testKnownGap_tallSurfacesOverhangShortScreens`, which asserted
    // the BUG: the panel was clamped to the screen while the island inside it was
    // not, so See All lost 22-212pt off the bottom depending on the display and a
    // 460pt greeting lost its button on a 13in with a Dock. The island is now capped
    // at `maxSurfaceHeight` and scrolls instead.

    /// Every surface, every display, every fleet size, both content extremes.
    func testEverySurfaceStaysInsideTheVisibleFrame() {
        let surfaces: [(IslandSurface, CGFloat?)] = [
            (.overview, nil),
            (.library, nil),
            (.welcome, 379),          // measured greeting height at the real column
            (.welcome, 700),          // a greeting that outgrew any prediction
            (.detail, 222),           // shortest real card
            (.detail, 252),           // long-summary card
            (.detail, 900),           // absurd card: must scroll, must not overhang
        ]
        for (name, screen) in Self.realWorldScreens + Self.screens.map({ ("synthetic", $0) }) {
            for n in 0...20 {
                for (surface, content) in surfaces {
                    let l = layout(screen, n, surface, content: content)
                    let island = l.expandedRect
                    let label = "\(name) n=\(n) \(surface) content=\(content.map(String.init) ?? "nil")"
                    XCTAssertGreaterThanOrEqual(island.minY, screen.minY - 0.01,
                                                "island hangs below the screen: \(label)")
                    XCTAssertLessThanOrEqual(island.maxY, screen.maxY + 0.01,
                                             "island runs off the top: \(label)")
                    XCTAssertTrue(l.panelFrame.insetBy(dx: -0.01, dy: -0.01).contains(island),
                                  "panel does not contain its island: \(label)")
                    XCTAssertGreaterThanOrEqual(island.height, IslandMetrics.minSurfaceHeight - 0.01,
                                                "surface collapsed to nothing: \(label)")
                }
            }
        }
    }

    /// The card that started this: its height must come from its own content, not
    /// from how many cubes happen to be on the rail. A 1-cube rail used to give a
    /// 222pt card 174pt of envelope.
    func testCardHeightFollowsItsContentNotTheFleet() {
        for n in 1...12 {
            let short = layout(Self.laptop, n, .detail, content: 222)
            let long = layout(Self.laptop, n, .detail, content: 252)
            XCTAssertEqual(short.expandedHeight, 222, accuracy: 0.01,
                           "short card must be its own height at n=\(n)")
            XCTAssertEqual(long.expandedHeight, 252, accuracy: 0.01,
                           "long card must be its own height at n=\(n)")
            XCTAssertFalse(short.isHeightLimitedByScreen, "a card fits a 1080p screen")
        }
    }

    /// Invariant 3, now stated precisely: HOVER may never move the island's top edge,
    /// because the cursor holding it open is inside the old rect. An explicit surface
    /// has no such loop and may rise — but only as far as it needs, and never past
    /// the top of the visible frame.
    func testOnlyExplicitSurfacesMayRiseAboveTheAnchor() {
        for (name, screen) in Self.realWorldScreens {
            for n in 0...20 {
                let hover = layout(screen, n, .overview)
                XCTAssertEqual(hover.surfaceTop, hover.anchorTop, accuracy: 0.01,
                               "hover moved the anchor on \(name) (n=\(n))")

                for (surface, content) in [(IslandSurface.library, nil),
                                           (.welcome, CGFloat(379)),
                                           (.detail, CGFloat(252))] as [(IslandSurface, CGFloat?)] {
                    let l = layout(screen, n, surface, content: content)
                    XCTAssertGreaterThanOrEqual(l.surfaceTop, l.anchorTop - 0.01,
                                                "a surface may rise, never sink (\(name), \(surface))")
                    XCTAssertLessThanOrEqual(l.surfaceTop,
                                             screen.maxY - IslandMetrics.slackTop + 0.01,
                                             "rose past the top of the screen (\(name), \(surface))")
                    if l.preferredHeight <= l.roomBelowAnchor {
                        XCTAssertEqual(l.surfaceTop, l.anchorTop, accuracy: 0.01,
                                       "a surface that fits below must not move (\(name), \(surface))")
                    }
                }
            }
        }
    }

    /// See All was the worst offender: 640pt against ~485pt of room below the anchor
    /// on a 13in. It must now fit whole on every laptop, or say it is scrolling.
    func testSeeAllFitsOnEveryRealDisplay() {
        for (name, screen) in Self.realWorldScreens {
            let l = layout(screen, 4, library: true)
            XCTAssertGreaterThanOrEqual(l.expandedRect.minY, screen.minY - 0.01,
                                        "See All still clips on \(name)")
            if l.isHeightLimitedByScreen {
                XCTAssertLessThan(l.expandedHeight, IslandMetrics.libraryHeight,
                                  "limited but full height on \(name)")
            } else {
                XCTAssertEqual(l.expandedHeight, IslandMetrics.libraryHeight, accuracy: 0.01,
                               "unlimited but not full height on \(name)")
            }
        }
    }
}
