import XCTest
@testable import Perch

/// Placement: the same invariants the right edge has always had, asserted on all
/// four edges, headlessly.
///
/// This is the whole reason the arithmetic lives in `Geometry.swift`. The developer
/// uses one edge daily; the other three would rot silently, and a placement bug looks
/// exactly like "Perch is broken" to whoever picked that edge.
final class PlacementTests: XCTestCase {
    /// visibleFrame with the menu bar gone and a Dock on the left, which is this
    /// machine's arrangement, plus a couple of shapes that stress the short axis.
    private static let screens: [(String, CGRect)] = [
        ("16in, left dock", CGRect(x: 74, y: 0, width: 1654, height: 1080)),
        ("13in Air, left dock", CGRect(x: 74, y: 0, width: 1396, height: 919)),
        ("1080p external", CGRect(x: 0, y: 0, width: 1920, height: 1055)),
        ("ultrawide", CGRect(x: 0, y: 0, width: 3440, height: 1415)),
    ]

    private func layout(_ visible: CGRect, _ edge: IslandEdge, _ n: Int,
                        surface: IslandSurface = .overview,
                        content: CGFloat? = nil, notch: CGRect? = nil) -> IslandLayout {
        IslandLayout(visible: visible, slotCount: n, surface: surface,
                     contentHeight: content, edge: edge, notch: notch)
    }

    // MARK: The weld

    /// Invariant 1 on every edge: the island's welded side sits exactly ON the screen
    /// edge, and the panel with it. A 1pt gap here is the "detached island" bug.
    func testEveryEdgeStaysWelded() {
        for (name, screen) in Self.screens {
            for edge in IslandEdge.allCases {
                for n in 0...20 {
                    for expanded in [false, true] {
                        let l = layout(screen, edge, n)
                        let r = l.islandRect(expanded: expanded)
                        let context = "\(name)/\(edge)/n=\(n)/expanded=\(expanded)"
                        switch edge {
                        case .right:
                            XCTAssertEqual(r.maxX, screen.maxX, accuracy: 0.01, context)
                        case .left:
                            XCTAssertEqual(r.minX, screen.minX, accuracy: 0.01, context)
                        case .top:
                            XCTAssertEqual(r.maxY, screen.maxY, accuracy: 0.01, context)
                        case .bottom:
                            XCTAssertEqual(r.minY, screen.minY, accuracy: 0.01, context)
                        }
                    }
                }
            }
        }
    }

    // MARK: Containment

    func testNoEdgeEverLeavesTheScreen() {
        let cases: [(IslandSurface, CGFloat?)] = [
            (.overview, nil), (.library, nil), (.welcome, 399), (.settings, 344),
            (.detail, 242), (.detail, 900),
        ]
        for (name, screen) in Self.screens {
            for edge in IslandEdge.allCases {
                for n in 0...24 {
                    for (surface, content) in cases {
                        let l = layout(screen, edge, n, surface: surface, content: content)
                        let r = l.expandedRect
                        let context = "\(name)/\(edge)/n=\(n)/\(surface)"
                        XCTAssertGreaterThanOrEqual(r.minX, screen.minX - 0.01,
                                                    "off the left: \(context)")
                        XCTAssertLessThanOrEqual(r.maxX, screen.maxX + 0.01,
                                                 "off the right: \(context)")
                        XCTAssertGreaterThanOrEqual(r.minY, screen.minY - 0.01,
                                                    "off the bottom: \(context)")
                        XCTAssertLessThanOrEqual(r.maxY, screen.maxY + 0.01,
                                                 "off the top: \(context)")
                        XCTAssertTrue(l.panelFrame.insetBy(dx: -0.51, dy: -0.51).contains(r),
                                      "panel does not contain its island: \(context)")
                    }
                }
            }
        }
    }

    // MARK: The hover trigger

    /// The trigger may only ever grow, on every edge. This is what stops the island
    /// moving out from under the cursor that opened it — the 4Hz flicker.
    func testHoverZoneIsMonotonicOnEveryEdge() {
        for (name, screen) in Self.screens {
            for edge in IslandEdge.allCases {
                for n in 0...20 {
                    let l = layout(screen, edge, n)
                    let collapsed = l.hoverZone(expanded: false)
                    let expanded = l.hoverZone(expanded: true)
                    let context = "\(name)/\(edge)/n=\(n)"
                    XCTAssertTrue(expanded.insetBy(dx: -0.01, dy: -0.01).contains(collapsed),
                                  "expanded trigger lost part of the collapsed one: \(context)")
                }
            }
        }
    }

    /// Vertical edges pin the leading corner; horizontal edges pin the centre and grow
    /// both ways. Either way the collapsed island stays inside the expanded one.
    func testGrowthDirectionPerEdge() {
        let screen = Self.screens[0].1
        for n in [1, 4, 9] {
            for edge in IslandEdge.allCases {
                let l = layout(screen, edge, n)
                let c = l.collapsedRect, e = l.expandedRect
                switch edge {
                case .right, .left:
                    XCTAssertEqual(c.maxY, e.maxY, accuracy: 0.01,
                                   "\(edge) must not move its top edge on hover (n=\(n))")
                case .top:
                    XCTAssertEqual(c.midX, e.midX, accuracy: 0.51,
                                   "top placement must grow symmetrically (n=\(n))")
                    XCTAssertGreaterThan(e.height, c.height,
                                         "top placement must grow downward (n=\(n))")
                case .bottom:
                    XCTAssertEqual(c.midX, e.midX, accuracy: 0.51,
                                   "bottom placement must grow symmetrically (n=\(n))")
                    XCTAssertGreaterThan(e.height, c.height,
                                         "bottom placement must grow upward (n=\(n))")
                }
            }
        }
    }

    // MARK: Cube overflow

    /// A horizontal edge cannot hold a big fleet. It must show what fits and account
    /// for the rest — never silently drop a session, and never run off the screen.
    func testHorizontalEdgesOverflowInsteadOfRunningOffTheScreen() {
        for (name, screen) in Self.screens {
            for edge in [IslandEdge.top, .bottom] {
                for n in [1, 6, 12, 20, 40] {
                    let l = layout(screen, edge, n)
                    let context = "\(name)/\(edge)/n=\(n)"
                    XCTAssertEqual(l.visibleCubeCount + l.hiddenCubeCount, n,
                                   "cubes vanished: \(context)")
                    XCTAssertLessThanOrEqual(l.collapsedExtent, l.maxCollapsedExtent + 0.01,
                                             "strip outgrew its edge: \(context)")
                    XCTAssertLessThanOrEqual(l.collapsedRect.width, screen.width + 0.01,
                                             "strip wider than the screen: \(context)")
                    if n > 12 {
                        XCTAssertTrue(l.hasCubeOverflow, "40 cubes must overflow: \(context)")
                    }
                }
            }
        }
    }

    /// The same mechanism retires the old vertical-edge bug: a fleet taller than the
    /// screen used to run off the bottom of the rail.
    func testVerticalRailOverflowsInsteadOfClipping() {
        let short = CGRect(x: 0, y: 0, width: 1280, height: 700)
        let l = layout(short, .right, 40)
        XCTAssertTrue(l.hasCubeOverflow, "40 cubes cannot fit 700pt of screen")
        XCTAssertLessThanOrEqual(l.collapsedRect.height, short.height + 0.01)
        XCTAssertEqual(l.visibleCubeCount + l.hiddenCubeCount, 40)
    }

    // MARK: The notch

    /// Top placement is meant to read as the notch growing, so the collapsed pill is
    /// centred on the NOTCH, not on the screen — they are not the same point when the
    /// menu bar's two halves are uneven.
    func testTopPlacementCentresOnTheNotchWhenThereIsOne() {
        let screen = CGRect(x: 0, y: 0, width: 1728, height: 1080)
        let offCentreNotch = CGRect(x: 800, y: 1043, width: 200, height: 37)
        let withNotch = layout(screen, .top, 3, notch: offCentreNotch)
        let without = layout(screen, .top, 3)
        XCTAssertEqual(withNotch.collapsedRect.midX, offCentreNotch.midX, accuracy: 0.51,
                       "the pill must sit on the notch it is merging with")
        XCTAssertEqual(without.collapsedRect.midX, screen.midX, accuracy: 0.51,
                       "with no notch, centre on the screen")
    }

    /// A notch near the end of a wide surface must not push the island off the screen.
    func testNotchNeverPushesTheIslandOffScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1728, height: 1080)
        for x in [0.0, 40.0, 800.0, 1500.0, 1700.0] as [CGFloat] {
            let notch = CGRect(x: x, y: 1043, width: 200, height: 37)
            let l = layout(screen, .top, 3, surface: .library, notch: notch)
            XCTAssertGreaterThanOrEqual(l.expandedRect.minX, screen.minX - 0.01,
                                        "notch at x=\(x) pushed the island off the left")
            XCTAssertLessThanOrEqual(l.expandedRect.maxX, screen.maxX + 0.01,
                                     "notch at x=\(x) pushed the island off the right")
        }
    }

    // MARK: Dock exclusion

    @MainActor
    func testTheDocksEdgeIsNeverOffered() {
        let blocked = DockPresence.dockEdge(screen: NSScreen.main)
        let available = DockPresence.availableEdges(screen: NSScreen.main)
        XCTAssertEqual(available.count, IslandEdge.allCases.count - 1,
                       "exactly one edge is the Dock's")
        if let blocked {
            XCTAssertFalse(available.contains(blocked),
                           "\(blocked) is the Dock's edge and must not be offered")
            XCTAssertFalse(DockPresence.isAvailable(blocked, screen: NSScreen.main))
        }
        XCTAssertTrue(available.contains(.top),
                      "macOS has no top Dock, so top is always available")
    }

    /// A hand-edited prefs file must not be able to put the island under the Dock.
    @MainActor
    func testPrefsRefusesTheDocksEdge() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-placement-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let prefs = Prefs(url: url)
        XCTAssertEqual(prefs.placement, .right, "the default is where it has always been")

        if let blocked = DockPresence.dockEdge(screen: NSScreen.main) {
            XCTAssertFalse(prefs.setPlacement(blocked), "accepted the Dock's edge")
            XCTAssertNotEqual(prefs.placement, blocked)
        }
        XCTAssertTrue(prefs.setPlacement(.top))
        XCTAssertEqual(Prefs(url: url).placement, .top, "placement must persist")
    }
}
