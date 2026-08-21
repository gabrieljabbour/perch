import XCTest
@testable import Perch

/// A brute-force sweep over every geometry combination, asserting only the universal
/// truths: the island stays on the display, the panel contains it, nothing is degenerate
/// or NaN, and no cube is silently lost.
///
/// Written as a throwaway self-review and kept, because it immediately found a bug that
/// every scenario-shaped test had missed — on the top edge the panel was clamped to the
/// VISIBLE frame while the island legitimately starts above it, in the menu bar row, so
/// with a large fleet the window was 25pt shorter than its own content. Scenario tests
/// each pick plausible inputs; this one picks all of them. It costs ~60ms.
final class GeometryCombinationSweep: XCTestCase {
    func testEveryEdgeSurfaceFleetAndNotchCombination() {
        let screens: [(String, CGRect, CGRect)] = [
            ("16in+dock+notch", CGRect(x: 74, y: 0, width: 1654, height: 1084),
             CGRect(x: 0, y: 0, width: 1728, height: 1117)),
            ("13in scaled", CGRect(x: 0, y: 74, width: 1280, height: 701),
             CGRect(x: 0, y: 0, width: 1280, height: 800)),
            ("tiny", CGRect(x: 0, y: 0, width: 800, height: 420),
             CGRect(x: 0, y: 0, width: 800, height: 450)),
            ("ultrawide", CGRect(x: 0, y: 0, width: 3440, height: 1415),
             CGRect(x: 0, y: 0, width: 3440, height: 1440)),
        ]
        let surfaces: [(IslandSurface, CGFloat?)] = [
            (.overview, nil), (.library, nil), (.welcome, 399), (.settings, 344),
            (.detail, 242), (.detail, 1200),
        ]
        var problems: [String] = []
        for (name, visible, full) in screens {
            let notch = CGRect(x: full.midX - 92, y: full.maxY - 32, width: 185, height: 32)
            for edge in IslandEdge.allCases {
                for eyes in [true, false] {
                    for n in [0, 1, 3, 12, 40] {
                        for (surface, content) in surfaces {
                            for withNotch in [false, true] {
                                let l = IslandLayout(
                                    visible: visible, slotCount: n, surface: surface,
                                    contentHeight: content, showEyes: eyes, edge: edge,
                                    notch: withNotch ? notch : nil, full: full)
                                let tag = "\(name)/\(edge)/eyes=\(eyes)/n=\(n)/\(surface)"
                                    + "/notch=\(withNotch)"
                                for (label, r) in [("collapsed", l.collapsedRect),
                                                   ("expanded", l.expandedRect)] {
                                    // The island may never leave the display's own frame.
                                    if r.minX < full.minX - 0.5 || r.maxX > full.maxX + 0.5
                                        || r.minY < full.minY - 0.5
                                        || r.maxY > full.maxY + 0.5 {
                                        problems.append("\(label) off-display: \(tag) \(r)")
                                    }
                                    if r.width < 1 || r.height < 1 {
                                        problems.append("\(label) degenerate: \(tag) \(r)")
                                    }
                                    if r.width.isNaN || r.height.isNaN {
                                        problems.append("\(label) NaN: \(tag)")
                                    }
                                }
                                if !l.panelFrame.insetBy(dx: -1, dy: -1)
                                    .contains(l.expandedRect) {
                                    problems.append("panel misses island: \(tag) "
                                        + "panel=\(l.panelFrame) island=\(l.expandedRect)")
                                }
                                if l.visibleCubeCount + l.hiddenCubeCount != n {
                                    problems.append("cubes lost: \(tag)")
                                }
                            }
                        }
                    }
                }
            }
        }
        // Print a bounded sample: 126 identical-shaped failures scroll the real signal
        // off the screen, and the first few name the combination that broke.
        for problem in problems.prefix(8) { print("  - \(problem)") }
        XCTAssertTrue(problems.isEmpty,
                      "\(problems.count) geometry problems across the sweep")
    }
}
