import XCTest
@testable import Perch

/// `Prefs` is read at launch, before anything is on screen.
///
/// A trap here means Perch does not start at all — the worst failure the app has, and
/// the least visible cause, because the file is edited by hand (the owner's own alias
/// bug was fixed by editing it), synced, and written during a crash. The contract is
/// fail-open: an unreadable or nonsensical store must load as DEFAULTS, never throw, and
/// never lose the user's other settings because one field was wrong.
final class PrefsRobustnessTests: XCTestCase {
    private var files: [URL] = []

    override func tearDown() {
        for url in files { try? FileManager.default.removeItem(at: url) }
        files = []
        super.tearDown()
    }

    @MainActor
    private func store(_ contents: String) -> Prefs {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-prefs-fuzz-\(UUID().uuidString).json")
        try? contents.write(to: url, atomically: true, encoding: .utf8)
        files.append(url)
        return Prefs(url: url)
    }

    @MainActor
    private func storeBytes(_ bytes: [UInt8]) -> Prefs {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-prefs-fuzz-\(UUID().uuidString).json")
        try? Data(bytes).write(to: url)
        files.append(url)
        return Prefs(url: url)
    }

    // MARK: Nothing may prevent a launch

    @MainActor
    func testNoFileContentsCanStopPerchStarting() {
        let nul = String(UnicodeScalar(0))
        let hostile: [String: String] = [
            "empty": "",
            "whitespace": "   \n\t ",
            "not json": "this is not json",
            "truncated": "{\"v\": 5, \"icons\": {",
            "array": "[1, 2, 3]",
            "bare null": "null",
            "bare number": "42",
            "wrong types": #"{"v": "five", "icons": [], "aliases": 7, "pinnedSessionIDs": {}, "hiddenRailSessions": "x", "hasSeenWelcome": "yes", "showEyes": "no", "appearance": 9, "hideUntilHover": [], "placement": {}}"#,
            "null fields": #"{"v": null, "icons": null, "aliases": null, "showEyes": null, "appearance": null, "placement": null}"#,
            "unknown appearance": #"{"v": 5, "appearance": "hologram"}"#,
            "unknown placement": #"{"v": 5, "placement": "diagonal"}"#,
            "nul bytes": "{\"v\": 5, \"aliases\": {\"a\": \"b\(nul)c\"}}",
            "huge alias": "{\"v\": 5, \"aliases\": {\"a\": \"\(String(repeating: "x", count: 300_000))\"}}",
            "deep nesting": #"{"v": 5, "icons": {"a": {"symbol": {"b": {"c": [1]}}}}}"#,
            "duplicate keys": #"{"v": 4, "v": 5, "showEyes": true, "showEyes": false}"#,
            "future version": #"{"v": 99, "showEyes": false, "somethingNew": {"a": 1}}"#,
        ]
        for (name, contents) in hostile {
            let prefs = store(contents)
            // Reading every accessor is the point: a lazily-decoded field would trap
            // here rather than at load.
            _ = prefs.showEyes
            _ = prefs.appearance
            _ = prefs.hideUntilHover
            _ = prefs.placement
            _ = prefs.hiddenFromRailCount
            _ = prefs.shouldShowWelcome
            XCTAssertNotNil(prefs, name)
        }
        _ = storeBytes([0xFF, 0xFE, 0x00, 0x01, 0x02, 0x03])
        _ = storeBytes([])
    }

    /// An unreadable store must fall back to DEFAULTS, not to Swift's zero values —
    /// otherwise a corrupt file silently turns the face off and hides the rail.
    @MainActor
    func testAnUnreadableStoreLoadsTheDefaultBehaviour() {
        for contents in ["", "not json", "[1,2,3]", "null"] {
            let prefs = store(contents)
            XCTAssertTrue(prefs.showEyes, "corrupt store lost the face: \(contents)")
            XCTAssertEqual(prefs.appearance, .solid, contents)
            XCTAssertFalse(prefs.hideUntilHover, "corrupt store hid the rail: \(contents)")
            XCTAssertEqual(prefs.placement, .right, contents)
        }
    }

    /// A value this build does not understand must not take the rest of the file with
    /// it — that is the difference between "one setting reverts" and "everything does".
    @MainActor
    func testAnUnknownEnumValueDoesNotDiscardTheOtherSettings() {
        let prefs = store(#"{"v": 5, "appearance": "hologram", "showEyes": false, "hideUntilHover": true}"#)
        XCTAssertEqual(prefs.appearance, .solid, "unknown value falls back")
        XCTAssertFalse(prefs.showEyes, "but the other settings survive it")
        XCTAssertTrue(prefs.hideUntilHover)
    }

    /// A directory where the file should be: this happens with sync conflicts.
    @MainActor
    func testADirectoryInPlaceOfTheFileIsSurvivable() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-prefs-dir-\(UUID().uuidString).json")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        files.append(url)
        let prefs = Prefs(url: url)
        XCTAssertTrue(prefs.showEyes)
        // And a write against it must fail silently rather than trapping.
        prefs.setShowEyes(false)
        XCTAssertFalse(prefs.showEyes, "the choice still applies for this run")
    }

    /// A file that DECODES means "existing install", so the greeting stays away.
    ///
    /// An UNREADABLE file is deliberately different: `Prefs.load` documents "fail open,
    /// treat as fresh", so a corrupt store may offer the tour again. My first version of
    /// this test asserted the opposite and was wrong — the documented choice is
    /// defensible (a stray empty file must not rob a genuinely new user of the tour) and
    /// the cost of being wrong the other way is only seeing it twice. Recorded here so
    /// the behaviour is a decision rather than an accident.
    @MainActor
    func testAFileThatDecodesMeansTheUserHasSeenTheGreeting() {
        XCTAssertFalse(store("{}").shouldShowWelcome, "an empty object is a real store")
        XCTAssertFalse(store(#"{"v": 5}"#).shouldShowWelcome)
        for unreadable in ["", "not json", "[1,2,3]"] {
            XCTAssertTrue(store(unreadable).shouldShowWelcome,
                          "documented: an unreadable store fails open as fresh")
        }
    }
}
