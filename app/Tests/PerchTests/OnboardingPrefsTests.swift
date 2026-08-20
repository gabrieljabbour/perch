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

    // MARK: Copy budget — the greeting must fit the empty-fleet island (132pt
    // of content height, no scrolling, island never grown). Every string fits
    // on one 252pt line at the 9.5pt body size, so none may exceed 56 chars.

    func testWelcomeCopyFitsTheBudget() {
        let strings = [WelcomeCopy.title1, WelcomeCopy.sub1, WelcomeCopy.arrival1,
                       WelcomeCopy.title2, WelcomeCopy.ethos2,
                       WelcomeCopy.gotIt, WelcomeCopy.next]
            + WelcomeCopy.legend1.map(\.1) + WelcomeCopy.bullets2

        for string in strings {
            XCTAssertLessThanOrEqual(string.count, 56, string)
        }
        XCTAssertEqual(WelcomeCopy.legend1.count, 3)
        XCTAssertEqual(WelcomeCopy.bullets2.count, 4)
    }
}
