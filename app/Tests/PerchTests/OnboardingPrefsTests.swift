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

    // MARK: Fit — renders every page in an NSHostingView and asserts the natural
    // height stays inside the greeting's welcome envelope. A copy or layout change
    // that outgrows it fails here, loudly, instead of truncating on a user's screen.
    @MainActor
    func testWelcomeViewFitsTheWelcomeEnvelope() {
        for page in 0..<WelcomeCopy.pageCount {
            let host = NSHostingView(rootView: WelcomeView(onDismiss: {}, startPage: page))
            let fit = host.fittingSize
            XCTAssertLessThanOrEqual(fit.height,
                IslandMetrics.welcomeHeight - RailWindow.padV * 2,
                "greeting page \(page) must never outgrow the welcome envelope " +
                "(got \(fit.height)pt)")
        }
    }
}
