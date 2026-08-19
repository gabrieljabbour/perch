import XCTest
import SQLite3
@testable import Perch

final class SessionHistoryScannerTests: XCTestCase {
    func testFindsSupportedToolsIncludingClaudeDesktopAndExcludesCodexSubagents() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }

        let claudeID = UUID().uuidString.lowercased()
        let claudeDirectory = root.appendingPathComponent(".claude/projects/-tmp-claude-project")
        try write("{\"type\":\"user\",\"cwd\":\"/tmp/claude-project\",\"message\":{\"content\":\"Fix login\"}}\n",
                  to: claudeDirectory.appendingPathComponent("\(claudeID).jsonl"))
        try write("{\"entries\":[{\"sessionId\":\"\(claudeID)\",\"summary\":\"Repair login flow\",\"firstPrompt\":\"Fix login\"}]}",
                  to: claudeDirectory.appendingPathComponent("sessions-index.json"))
        let archivedClaudeID = UUID().uuidString.lowercased()
        try write("{\"type\":\"user\",\"cwd\":\"/tmp/claude-project\",\"message\":{\"content\":\"Can you fix the archived navigation bug?\"}}\n",
                  to: claudeDirectory.appendingPathComponent("\(archivedClaudeID).jsonl"))

        let codexID = UUID().uuidString.lowercased()
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(codexID)\",\"cwd\":\"/tmp/codex-project\",\"source\":\"vscode\",\"originator\":\"Codex Desktop\"}}\n",
                  to: root.appendingPathComponent(".codex/sessions/2026/08/rollout-\(codexID).jsonl"))
        try writeCodexIndex(root: root, id: codexID)
        let childID = UUID().uuidString.lowercased()
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(childID)\",\"cwd\":\"/tmp/codex-project\",\"thread_source\":\"subagent\"}}\n",
                  to: root.appendingPathComponent(".codex/sessions/2026/08/rollout-\(childID).jsonl"))

        let amplifierID = UUID().uuidString.lowercased()
        let amp = root.appendingPathComponent(".amplifier/projects/demo/\(amplifierID)")
        try write("{\"session_id\":\"\(amplifierID)\",\"working_dir\":\"/tmp/amplifier-project\",\"name\":\"Export invoices\",\"description\":\"PDF export is ready for review\"}",
                  to: amp.appendingPathComponent("metadata.json"))
        try write("{\"event\":\"prompt:submit\",\"data\":{\"prompt\":\"Export PDF\"}}\n",
                  to: amp.appendingPathComponent("events.jsonl"))

        let desktopID = "local_\(UUID().uuidString.lowercased())"
        let desktop = root.appendingPathComponent(
            "Library/Application Support/Claude/local-agent-mode-sessions/account/org"
        )
        try write("{\"sessionId\":\"\(desktopID)\",\"title\":\"Review launch copy\",\"initialMessage\":\"Check the launch page\",\"lastActivityAt\":1787094435000,\"userSelectedFolders\":[\"/tmp/desktop-project\"]}",
                  to: desktop.appendingPathComponent("\(desktopID).json"))
        try write("{\"type\":\"assistant\",\"content\":\"The launch copy is ready.\"}\n",
                  to: desktop.appendingPathComponent("\(desktopID)/audit.jsonl"))

        let found = SessionHistoryScanner.scan(home: root)
        XCTAssertEqual(Set(found.map(\.source)), [.claude, .claudeDesktop, .codex, .amplifier])
        XCTAssertEqual(found.count, 5)
        XCTAssertFalse(found.contains { $0.id == childID })

        let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        XCTAssertEqual(byID[claudeID]?.title, "Repair login flow")
        XCTAssertEqual(byID[archivedClaudeID]?.title, "Fix the archived navigation bug?")
        XCTAssertEqual(byID[codexID]?.title, "Improve session naming")
        XCTAssertEqual(byID[codexID]?.summary, "Use the tool's local thread metadata")
        XCTAssertEqual(byID[codexID]?.nativeApp, true)
        XCTAssertEqual(byID[amplifierID]?.title, "Export invoices")
        XCTAssertEqual(byID[amplifierID]?.summary, "PDF export is ready for review")
        XCTAssertEqual(byID[desktopID]?.title, "Review launch copy")
        XCTAssertEqual(byID[desktopID]?.summary, "The launch copy is ready.")
        XCTAssertEqual(byID[desktopID]?.project, "desktop-project")
    }

    func testCachedTranscriptCannotKeepInflatedWatcherRestartTime() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-history-clock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID().uuidString.lowercased()
        let url = root.appendingPathComponent(".codex/sessions/2026/08/rollout-\(id).jsonl")
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(id)\",\"cwd\":\"/tmp/project\"}}\n",
                  to: url)
        let modified = try XCTUnwrap(
            url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        )
        let cached = HistoricalSession(
            id: id, source: .codex, project: "project", cwd: "/tmp/project",
            summary: "Done", lastActivity: modified.addingTimeInterval(7_200),
            transcriptPath: url.path, transcriptModifiedAt: modified, resumable: true
        )

        let found = SessionHistoryScanner.scan(home: root, existing: [id: cached])
        XCTAssertEqual(found.first(where: { $0.id == id })?.lastActivity, modified)
    }

    func testShortTitlesNormalizeWhitespaceAndAllowMultipleWords() {
        XCTAssertEqual(Prefs.validatedAlias("  Login   button\ncleanup  "), "Login button cleanup")
        XCTAssertNil(Prefs.validatedAlias(""))
        XCTAssertNil(Prefs.validatedAlias(String(repeating: "x", count: 49)))
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func writeCodexIndex(root: URL, id: String) throws {
        let url = root.appendingPathComponent(".codex/state_5.sqlite")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        guard let database else { return }
        defer { sqlite3_close(database) }

        let sql = """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                title TEXT,
                preview TEXT,
                first_user_message TEXT,
                name TEXT
            );
            INSERT INTO threads (id, title, preview, first_user_message, name)
            VALUES ('\(id)', 'Improve session naming',
                    'Use the tool''s local thread metadata', 'Fallback prompt', NULL);
            """
        var error: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(database, sql, nil, nil, &error)
        let message = error.map { String(cString: $0) }
        sqlite3_free(error)
        XCTAssertEqual(result, SQLITE_OK, message ?? "SQLite fixture failed")
    }
}
