import XCTest
@testable import Perch

final class SessionHistoryScannerTests: XCTestCase {
    func testFindsThreeSupportedToolsAndExcludesCodexSubagents() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }

        let claudeID = UUID().uuidString.lowercased()
        try write("{\"type\":\"user\",\"cwd\":\"/tmp/claude-project\",\"message\":{\"content\":\"Fix login\"}}\n",
                  to: root.appendingPathComponent(".claude/projects/-tmp-claude-project/\(claudeID).jsonl"))

        let codexID = UUID().uuidString.lowercased()
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(codexID)\",\"cwd\":\"/tmp/codex-project\"}}\n",
                  to: root.appendingPathComponent(".codex/sessions/2026/08/rollout-\(codexID).jsonl"))
        let childID = UUID().uuidString.lowercased()
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(childID)\",\"cwd\":\"/tmp/codex-project\",\"thread_source\":\"subagent\"}}\n",
                  to: root.appendingPathComponent(".codex/sessions/2026/08/rollout-\(childID).jsonl"))

        let amplifierID = UUID().uuidString.lowercased()
        let amp = root.appendingPathComponent(".amplifier/projects/demo/\(amplifierID)")
        try write("{\"session_id\":\"\(amplifierID)\",\"working_dir\":\"/tmp/amplifier-project\"}",
                  to: amp.appendingPathComponent("metadata.json"))
        try write("{\"event\":\"prompt:submit\",\"data\":{\"prompt\":\"Export PDF\"}}\n",
                  to: amp.appendingPathComponent("events.jsonl"))

        let found = SessionHistoryScanner.scan(home: root)
        XCTAssertEqual(Set(found.map(\.source)), [.claude, .codex, .amplifier])
        XCTAssertEqual(found.count, 3)
        XCTAssertFalse(found.contains { $0.id == childID })
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
}
