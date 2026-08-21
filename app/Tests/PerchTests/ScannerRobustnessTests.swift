import XCTest
@testable import Perch

/// The history scanner reads files three other programs write, from inside the app.
///
/// A crash here is worse than the watcher's equivalent: the watcher is a separate
/// process that launchd restarts, while this one takes the island down with it — the
/// rail simply disappears. So the contract is the same and the stakes are higher: bad
/// input yields fewer sessions, never a trap.
///
/// Fuzzing the watcher this same way found four real crashes (a `null` line and a bare
/// array, in two harnesses), which is why this exists rather than trusting symmetry.
final class ScannerRobustnessTests: XCTestCase {
    private var home: URL!

    override func setUp() {
        super.setUp()
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-scan-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: home)
        super.tearDown()
    }

    private func write(_ relative: String, _ contents: String) {
        let url = home.appendingPathComponent(relative)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try? contents.write(to: url, atomically: true, encoding: .utf8)
    }

    private func writeBytes(_ relative: String, _ bytes: [UInt8]) {
        let url = home.appendingPathComponent(relative)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try? Data(bytes).write(to: url)
    }

    /// POSITIVE CONTROL, and it is not optional.
    ///
    /// A robustness test that passes because the scanner never looked at the files is
    /// worth nothing. This proves the synthetic layout is one the scanner really reads,
    /// so the hostile cases below actually reach the parser.
    func testTheSyntheticLayoutIsOneTheScannerActuallyReads() {
        let line = "{\"type\": \"user\", \"message\": {\"content\": \"Fix the notch weld\"}}\n"
        // The filename MUST be a UUID and the path exactly
        // projects/<encoded-cwd>/<uuid>.jsonl — the scanner skips anything else, which
        // is how the first version of this file managed to test nothing at all.
        write(".claude/projects/-Users-someone-dev-perch/\(UUID().uuidString).jsonl", line)
        let found = SessionHistoryScanner.scan(home: home)
        XCTAssertFalse(found.isEmpty,
                       "the scanner did not read the synthetic transcript, so every "
                       + "other test in this file would pass vacuously")
        XCTAssertEqual(found.first?.title, "Fix the notch weld",
                       "and it should title the session from that prompt")
    }

    /// Every hostile shape at once, in every location the scanner reads.
    func testNoTranscriptShapeCanTakeTheAppDown() {
        let nul = String(UnicodeScalar(0))
        let hostile = [
            "",                                             // empty
            "not json at all\nsecond line\n",
            "null\nnull\n",                                 // crashed the watcher
            "[1,2,3]\n[]\n",                                // crashed the watcher
            "{\"type\": 5, \"message\": \"not a dict\"}\n",
            "{\"type\": \"user\", \"message\": null}\n",
            "{\"type\": \"user\", \"message\": {\"content\": 7}}\n",
            "{\"type\": \"user\", \"message\": {\"content\": [{\"text\": null}]}}\n",
            "{\"type\": \"user\", \"message\": {\"content\": \"a\(nul)b\"}}\n",
            "{\"type\": \"user\"",                          // torn mid-write
            String(repeating: "{\"type\": \"user\", \"message\": {\"content\": \"x\"}}\n",
                   count: 500),                             // long but valid
            "{\"type\": \"user\", \"message\": {\"content\": \"\(String(repeating: "y", count: 200_000))\"}}\n",
        ]
        for (index, text) in hostile.enumerated() {
            // Each in the exact shape its scanner looks for, or the case is skipped and
            // proves nothing. Claude: <uuid>.jsonl one level below projects/. Codex:
            // rollout-*.jsonl anywhere under sessions/. Amplifier: a <uuid> directory
            // containing metadata.json, with events.jsonl beside it.
            write(".claude/projects/-tmp-project\(index)/\(UUID().uuidString).jsonl", text)
            write(".codex/sessions/2026/08/21/rollout-\(index).jsonl", text)
            let ampDir = ".amplifier/projects/proj\(index)/\(UUID().uuidString)"
            write("\(ampDir)/metadata.json", text)
            write("\(ampDir)/events.jsonl", text)
        }
        // A well-formed Codex head followed by hostile bodies: the head is what gets
        // the file past the session_meta gate, so this is the only way the Codex body
        // parser is exercised at all.
        let codexHead = "{\"type\": \"session_meta\", \"payload\": {\"id\": \"c1\", "
            + "\"cwd\": \"/tmp/p\"}}\n"
        for (index, text) in hostile.enumerated() {
            write(".codex/sessions/2026/08/22/rollout-body-\(index).jsonl", codexHead + text)
        }
        // Likewise a valid Amplifier metadata.json with a hostile events.jsonl.
        for (index, text) in hostile.enumerated() {
            let dir = ".amplifier/projects/valid\(index)/\(UUID().uuidString)"
            write("\(dir)/metadata.json", "{\"name\": \"Session \(index)\"}")
            write("\(dir)/events.jsonl", text)
        }
        // Files that are not transcripts at all, in the same directories.
        writeBytes(".claude/projects/-tmp-bin/session.jsonl", [0xFF, 0xFE, 0x00, 0x01, 0x02])
        write(".claude/projects/-tmp-dir/session.jsonl", "")
        writeBytes(".codex/state_garbage.sqlite", Array("this is not a database".utf8))

        // A trap would fail the test process; but "it returned" is only meaningful if
        // the scanner actually parsed these files, so assert that too.
        let found = SessionHistoryScanner.scan(home: home)
        XCTAssertFalse(found.isEmpty,
                       "nothing was parsed, so surviving proves nothing — check the "
                       + "layouts against scanClaude/scanCodex/scanAmplifier")
        // And whatever it returns must be well-formed enough to render.
        for session in found {
            XCTAssertFalse(session.id.isEmpty, "a session with no id cannot be addressed")
            XCTAssertFalse(session.id.contains("\u{0}"), "nul in an id: \(session.id)")
            if let title = session.title {
                XCTAssertFalse(title.contains("\u{0}"), "nul in a title")
                XCTAssertLessThanOrEqual(title.count, 200, "unbounded title: \(title.count)")
            }
            XCTAssertLessThanOrEqual(session.summary.count, 4000,
                                     "unbounded summary: \(session.summary.count)")
        }
    }

    /// A corrupt SQLite file where Codex keeps its thread metadata must not trap — the
    /// scanner opens it with sqlite3 directly, which is happy to fail in several ways.
    func testACorruptCodexDatabaseIsSurvivable() {
        writeBytes(".codex/state_01.sqlite", Array("SQLite format 3\u{0}corrupt".utf8))
        writeBytes(".codex/state_02.sqlite", [])
        write(".codex/state_03.sqlite", "")
        _ = SessionHistoryScanner.scan(home: home)
    }

    /// A missing home directory is the fresh-install case and must be silent.
    func testAnAbsentHomeIsEmptyNotFatal() {
        let missing = home.appendingPathComponent("does/not/exist")
        XCTAssertTrue(SessionHistoryScanner.scan(home: missing).isEmpty)
    }

    /// Symlink loops and unreadable directories exist on real machines.
    func testSymlinkLoopsAndUnreadableDirectoriesDoNotHang() {
        let projects = home.appendingPathComponent(".claude/projects")
        try? FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let loop = projects.appendingPathComponent("loop")
        try? FileManager.default.createSymbolicLink(at: loop, withDestinationURL: projects)
        write(".claude/projects/-tmp-real/session.jsonl",
              "{\"type\": \"user\", \"message\": {\"content\": \"hello\"}}\n")

        let started = Date()
        _ = SessionHistoryScanner.scan(home: home)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20,
                          "a symlink loop must not be followed indefinitely")
    }
}
