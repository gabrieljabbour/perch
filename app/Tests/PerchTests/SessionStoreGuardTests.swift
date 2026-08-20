import XCTest
@testable import Perch

/// Guards added in the QA round: H-APP-1 (malformed frame must not end a live slot),
/// M-APP-4 (older events must not overwrite newer state), M-APP-5 (bad ts = old).
@MainActor
final class SessionStoreGuardTests: XCTestCase {
    private var tmp: String = ""
    private var priorHome: String?

    override func setUp() {
        tmp = NSTemporaryDirectory() + "perch-store-tests-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: tmp + "/sessions", withIntermediateDirectories: true)
        priorHome = ProcessInfo.processInfo.environment["ASE_HOME"]
        setenv("ASE_HOME", tmp, 1)
    }

    override func tearDown() {
        if let priorHome { setenv("ASE_HOME", priorHome, 1) } else { unsetenv("ASE_HOME") }
        try? FileManager.default.removeItem(atPath: tmp)
    }

    private func write(_ event: String, ts: String, summary: String = "doing", session: String = "s-1") throws {
        let json = """
        {"v":1,"session":"\(session)","agent":"claude-code","parent":null,"project":"p","cwd":"/tmp","ts":"\(ts)","event":"\(event)","summary":"\(summary)","artifact":null}
        """
        let path = tmp + "/sessions/\(session).json"
        // Atomic like real emitters: tmp + rename.
        let tmpfile = tmp + "/sessions/.tmp-\(session)"
        try json.write(toFile: tmpfile, atomically: false, encoding: .utf8)
        _ = try? FileManager.default.removeItem(atPath: path)
        try FileManager.default.moveItem(atPath: tmpfile, toPath: path)
    }

    private func freshTs() -> String { ISODate.from(Date()) }

    func testMalformedFrameDoesNotEndLiveSlot() throws {
        try write("working", ts: freshTs())
        let store = SessionStore(demo: false)
        store.scan()
        XCTAssertEqual(store.slots.count, 1)
        XCTAssertEqual(store.slots[0].file?.event, .working)

        // A single corrupt frame (non-conforming emitter mid-write) must not end it.
        try "{ GARBAGE".write(toFile: tmp + "/sessions/s-1.json", atomically: false, encoding: .utf8)
        store.scan()
        XCTAssertEqual(store.slots.count, 1, "corrupt frame must not remove the session")
        XCTAssertEqual(store.slots[0].file?.event, .working, "slot state survives a malformed frame")

        // And when the emitter recovers, normal updates resume without re-alerting as
        // a fresh session (slot identity preserved).
        try write("working", ts: ISODate.from(Date()), summary: "recovered")
        store.scan()
        XCTAssertEqual(store.slots.count, 1)
        XCTAssertEqual(store.slots[0].file?.summary, "recovered")
    }

    func testOlderEventCannotOverwriteNewer() throws {
        let store = SessionStore(demo: false)
        try write("working", ts: freshTs(), summary: "newer")
        store.scan()
        XCTAssertEqual(store.slots[0].file?.summary, "newer")

        let older = ISODate.from(Date().addingTimeInterval(-120))
        try write("needs_input", ts: older, summary: "stale replay")
        store.scan()
        XCTAssertEqual(store.slots[0].file?.event, .working, "older must not replace newer")
        XCTAssertEqual(store.slots[0].file?.summary, "newer")
    }

    func testMalformedTimestampIsTreatedAsOld() throws {
        let store = SessionStore(demo: false)
        try write("needs_input", ts: "not-a-date", summary: "question")
        store.scan()
        // A needs_input with unparseable ts is maximally old: it must immediately fall
        // into the abandonment tier rather than nag forever.
        XCTAssertEqual(store.slots.first?.file?.event ?? .ended, .ended)
    }
}

@MainActor
final class PrefsRenameGuardTests: XCTestCase {
    /// A rename must never persist to a folder-level key: that poisoned every future
    /// chat opened from the same folder (owner hit this live: all new chats titled
    /// "Perch", with no UI affordance to clear it).
    func testRenameWithNoSessionIdentityFailsClosed() {
        let f = SessionFile(session: "", agent: "claude-code", project: "p", cwd: "/Users/test", event: .idle)
        XCTAssertFalse(Prefs.shared.setAlias("Perch", for: f),
                       "rename without a session id must not persist to a folder key")
    }
}
