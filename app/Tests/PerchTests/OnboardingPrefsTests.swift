import AppKit
import SwiftUI
import XCTest
@testable import Perch

/// The greeting's persistence contract: offered once per install, migrated to
/// "seen" for every pre-existing prefs file, fail-open on corruption.
@MainActor
final class OnboardingPrefsTests: XCTestCase {
    private var tempURLs: [URL] = []

    override func tearDown() {
        for url in tempURLs { try? FileManager.default.removeItem(at: url) }
        tempURLs = []
        super.tearDown()
    }

    private func tempURL(_ name: String = UUID().uuidString) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-onboarding-\(name).json")
        tempURLs.append(url)
        return url
    }

    private func write(_ contents: String, to url: URL) {
        try! contents.write(to: url, atomically: true, encoding: .utf8)
    }

    private func rawStore(at url: URL) -> [String: Any] {
        let data = try! Data(contentsOf: url)
        return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    func testAbsentStoreFileOffersWelcome() {
        let prefs = Prefs(url: tempURL())   // nothing on disk

        XCTAssertTrue(prefs.shouldShowWelcome)
    }

    func testExistingV1FileMigratesToSeen() {
        let url = tempURL()
        write(#"{"v":1,"icons":{}}"#, to: url)
        let prefs = Prefs(url: url)

        // A prefs file on disk at all means an existing install: no greeting.
        XCTAssertFalse(prefs.shouldShowWelcome)

        prefs.markWelcomeSeen()   // forces a save so the migration lands on disk
        let raw = rawStore(at: url)
        // The CURRENT schema version — v5 added the settings surface. An old file is
        // read, migrated and written forward; bump this deliberately when the schema
        // moves, and check the new keys default to the old behaviour while you are here.
        XCTAssertEqual(raw["v"] as? Int, 5)
        XCTAssertEqual(raw["hasSeenWelcome"] as? Bool, true)

        let reloaded = Prefs(url: url)
        XCTAssertFalse(reloaded.shouldShowWelcome)
    }

    func testExistingEmptyV3FileIsStillAnExistingInstall() {
        let url = tempURL()
        write(#"{"v":3}"#, to: url)
        let prefs = Prefs(url: url)

        XCTAssertFalse(prefs.shouldShowWelcome)
    }

    func testMarkSeenPersistsAcrossReload() {
        let url = tempURL()
        let prefs = Prefs(url: url)
        XCTAssertTrue(prefs.shouldShowWelcome)

        prefs.markWelcomeSeen()
        XCTAssertFalse(prefs.shouldShowWelcome)

        let reloaded = Prefs(url: url)
        XCTAssertFalse(reloaded.shouldShowWelcome)
    }

    func testCorruptFileIsTreatedAsFreshAndFailOpen() {
        let url = tempURL()
        write("this is not json, not even close {{{", to: url)
        let prefs = Prefs(url: url)

        XCTAssertTrue(prefs.shouldShowWelcome)
    }

    // MARK: Copy budget — light char caps so a page of text can never silently turn
    // into a wall. The RENDER test below is the real overflow gate (measured against
    // the envelope), so these caps are generous; the owner prioritised full sentences
    // over dense copy, and the envelope exists to serve that.

    func testWelcomeCopyFitsTheBudget() {
        for title in [WelcomeCopy.title1, WelcomeCopy.title2, WelcomeCopy.title3] {
            XCTAssertLessThanOrEqual(title.count, 40, title)
        }
        let body = [WelcomeCopy.sub1, WelcomeCopy.arrival1, WelcomeCopy.ethos2,
                    WelcomeCopy.line1, WelcomeCopy.line2, WelcomeCopy.line3,
                    WelcomeCopy.line4, WelcomeCopy.line5,
                    WelcomeCopy.bullet1, WelcomeCopy.bullet2, WelcomeCopy.bullet3,
                    WelcomeCopy.bullet4]
            + WelcomeCopy.verbs + WelcomeCopy.tidying
        for string in body {
            XCTAssertLessThanOrEqual(string.count, 180, string)
        }
        XCTAssertEqual(WelcomeCopy.pageCount, 3)
        XCTAssertEqual(WelcomeCopy.verbs.count, 5)
        XCTAssertEqual(WelcomeCopy.tidying.count, 5)
        XCTAssertEqual(WelcomeCopy.gotIt, "Got it")
        XCTAssertEqual(WelcomeCopy.next, "Next")
    }

    // MARK: Fit
    //
    // The version of this test that shipped measured `NSHostingView.fittingSize` on
    // an UNCONSTRAINED view — SwiftUI answered with the ideal single-line width
    // (804pt) and a height of 242pt, while the island gives the greeting 258pt and
    // the copy really needs 379pt. So the gate reported "fits" at welcomeHeight 212,
    // 228 and 320, every one of which truncated on screen. A measurement at the
    // wrong width is worse than no measurement: it launders a guess as a fact.
    //
    // The rule now: measure through `SurfaceMeasure`, which constrains the width, and
    // assert against the SCREEN the greeting has to survive on — not against a
    // constant that can be edited until the test passes.

    /// The legend teaches the colours, so each swatch must BE the colour the cube is
    /// painted with — same `Palette` entry, not a lookalike typed into the view — and
    /// no two lines may share a swatch or the legend teaches nothing.
    @MainActor
    func testLegendSwatchesMatchTheCubeColours() {
        XCTAssertEqual(WelcomeCopy.legend.count, 5)
        let swatches = WelcomeCopy.legend.map { Palette.legend(for: $0.state) }
        XCTAssertEqual(Set(swatches.map { $0.description }).count, swatches.count,
                       "two legend lines share a swatch")

        func cubeColour(_ event: SessionEvent, kind: AttentionKind? = nil) -> Color {
            var file = SessionFile(session: "s", event: event)
            file.ts = ISODate.now()
            if let kind { file.attention = Attention(priority: .high, kind: kind) }
            return TileView.color(for: file)
        }
        XCTAssertEqual(swatches[0].description, cubeColour(.working).description,
                       "blue line must be the working cube's blue")
        XCTAssertEqual(swatches[1].description,
                       cubeColour(.needsInput, kind: .confirm).description,
                       "amber line must be the needs-you cube's amber")
        XCTAssertEqual(swatches[2].description, cubeColour(.failed).description,
                       "red line must be the failed cube's vermillion")
        XCTAssertEqual(swatches[3].description, cubeColour(.done).description,
                       "green line must be the recently-done cube's green")
        XCTAssertEqual(swatches[4].description, cubeColour(.idle).description,
                       "gray line must be the calm cube's gray")
    }

    @MainActor
    func testGreetingIsMeasuredAtTheWidthTheIslandActuallyGives() {
        let column = SurfaceMeasure.unifiedContentWidth
        XCTAssertEqual(column, 258, accuracy: 0.01,
                       "the unified content column changed; re-derive the measurement")
        for page in 0..<WelcomeCopy.pageCount {
            let constrained = SurfaceMeasure.islandHeight(
                of: WelcomeView(onDismiss: {}, startPage: page), width: column)
            let unconstrained = NSHostingView(
                rootView: WelcomeView(onDismiss: {}, startPage: page)).fittingSize.height
            XCTAssertGreaterThan(constrained, unconstrained,
                "page \(page): wrapping at \(column)pt must cost height. If these are "
                + "equal the measurement has stopped constraining the width, which is "
                + "exactly the bug this test exists for.")
            XCTAssertLessThanOrEqual(constrained, SurfaceMeasure.welcomeIslandHeight(),
                "the envelope must be the tallest page, so paging cannot resize it")
        }
    }

    /// The greeting is the first thing a new user sees, frequently on the smallest
    /// Mac there is. It must fit whole — no scrolling on a first run — on every
    /// display Perch supports.
    @MainActor
    func testGreetingFitsWholeOnTheSmallestSupportedDisplay() {
        let needed = SurfaceMeasure.welcomeIslandHeight()
        // 13in MacBook Air at its default scaled resolution, menu bar and Dock
        // removed: the least vertical room a supported Mac has.
        let smallest = CGRect(x: 0, y: 74, width: 1470, height: 845)
        for n in 0...3 {
            let l = IslandLayout(visible: smallest, slotCount: n,
                                 surface: .welcome, contentHeight: needed)
            XCTAssertFalse(l.isHeightLimitedByScreen,
                "the greeting (\(needed)pt) must fit a 13in MacBook Air whole; it has "
                + "\(l.maxSurfaceHeight)pt. Trim the copy or split a page — do not "
                + "raise a constant.")
            XCTAssertGreaterThanOrEqual(l.expandedRect.minY, smallest.minY - 0.01,
                                        "greeting hangs off the bottom (n=\(n))")
        }
    }
}
