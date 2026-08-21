import AppKit
import SwiftUI
import XCTest
@testable import Perch

/// The agent marks are drawn geometry, not assets, so nothing but a render can
/// say whether a change made one of them a hairline or a solid blob. This
/// measures ink coverage inside the 24pt cube the rail actually draws.
///
/// The band is wide on purpose: it is a family check, not a pixel lock. Clawd
/// fills ~24% and the terminal glyph ~14%, so a mark under 8% is a faint
/// outlier on the rail and one over 30% has closed up into a shape you can no
/// longer read at 13pt.
final class AgentMarkRenderTests: XCTestCase {
    private func inkCoverage(agent: String) throws -> Double {
        let host = NSHostingView(rootView:
            AgentMarkView(agent: agent, size: 13)
                .frame(width: 24, height: 24)
        )
        host.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw XCTSkip("no bitmap rep available in this environment")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.bitmapData else { throw XCTSkip("no bitmap data") }
        let bytesPerPixel = rep.bitsPerPixel / 8
        var inked = 0
        var total = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let p = data + y * rep.bytesPerRow + x * bytesPerPixel
                // Alpha, not luminance: the amplifier mark's casing is a
                // near-black violet, so a brightness threshold would score the
                // half of the mark that carries contrast on light cubes as
                // "empty background".
                let alpha = Int(p[bytesPerPixel - 1])
                total += 1
                if alpha > 32 { inked += 1 }
            }
        }
        return Double(inked) / Double(total) * 100
    }

    func testAmplifierMarkInkCoverageStaysInFamilyBand() throws {
        let coverage = try inkCoverage(agent: "amplifier")
        XCTAssertGreaterThan(coverage, 8.0, "amplifier mark is a faint outlier: \(coverage)%")
        XCTAssertLessThan(coverage, 30.0, "amplifier mark has filled in solid: \(coverage)%")
        print("amplifier ink coverage: \(String(format: "%.2f", coverage))%")
    }

    func testClaudeMarkInkCoverageStaysInFamilyBand() throws {
        let coverage = try inkCoverage(agent: "claude")
        XCTAssertGreaterThan(coverage, 8.0, "claude mark is a faint outlier: \(coverage)%")
        XCTAssertLessThan(coverage, 40.0, "claude mark has filled in solid: \(coverage)%")
        print("claude ink coverage: \(String(format: "%.2f", coverage))%")
    }
}
