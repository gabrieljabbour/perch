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
        XCTAssertEqual(raw["v"] as? Int, 4)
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

    // MARK: Copy budget — the greeting owns a 212pt welcome envelope. These caps
    // only keep titles single-line and the body comfortably small; the RENDER test
    // below is the actual overflow gate. Owner directive: proper sentences beat
    // fragments, so the budget serves the copy, never the other way around.

    func testWelcomeCopyFitsTheBudget() {
        XCTAssertLessThanOrEqual(WelcomeCopy.title1.count, 34)
        XCTAssertLessThanOrEqual(WelcomeCopy.title2.count, 34)
        let body = [WelcomeCopy.sub1, WelcomeCopy.arrival1, WelcomeCopy.ethos2]
            + WelcomeCopy.legend1.map(\.1) + WelcomeCopy.bullets2
        for string in body {
            // Loose cap; the render test below is the real overflow gate.
            XCTAssertLessThanOrEqual(string.count, 164, string)
        }
        XCTAssertEqual(WelcomeCopy.legend1.count, 4)
        XCTAssertEqual(WelcomeCopy.bullets2.count, 4)
        XCTAssertEqual(WelcomeCopy.gotIt, "Got it")
        XCTAssertEqual(WelcomeCopy.next, "Next")
    }

    // MARK: Fit — the copy budget above guards char counts; this guards what
    // actually matters: the rendered greeting must fit its envelope. A layout
    // refactor that grows content past it fails here, not on a user's screen.
    func testWelcomeViewFitsTheWelcomeEnvelope() {
        let host = NSHostingView(rootView: WelcomeView(onDismiss: {}))
        let fit = host.fittingSize
        XCTAssertLessThanOrEqual(fit.height, IslandMetrics.welcomeHeight - RailWindow.padV * 2,
                                 "greeting must never outgrow the welcome envelope")
    }
}
