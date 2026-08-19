import XCTest
@testable import Perch

final class ResumeEngineTests: XCTestCase {
    func testBuildsExactToolCommandsAndQuotesValues() async {
        await MainActor.run {
            XCTAssertEqual(ResumeEngine.command(for: session(.claude)),
                           "cd '/tmp/Perch project' && claude --resume 'chat-id'")
            XCTAssertEqual(ResumeEngine.command(for: session(.codex)),
                           "codex -C '/tmp/Perch project' resume 'chat-id'")
            XCTAssertEqual(ResumeEngine.command(for: session(.amplifier)),
                           "cd '/tmp/Perch project' && amplifier resume 'chat-id'")
            XCTAssertNil(ResumeEngine.command(for: session(.claudeDesktop)))
            XCTAssertEqual(FocusEngine.nativeConversationURL(agent: "codex", sessionID: "chat-id")?.absoluteString,
                           "codex://threads/chat-id")
        }
    }

    private func session(_ source: HistoricalSession.Source) -> HistoricalSession {
        HistoricalSession(id: "chat-id", source: source, project: "Perch", cwd: "/tmp/Perch project",
                          summary: "Saved", lastActivity: Date(), transcriptPath: "/tmp/chat",
                          transcriptModifiedAt: Date(), resumable: true)
    }
}
