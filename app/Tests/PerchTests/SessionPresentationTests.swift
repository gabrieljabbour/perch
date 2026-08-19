import XCTest
@testable import Perch

final class SessionPresentationTests: XCTestCase {
    func testCompletionIsGreenForOneHourThenBecomesReady() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let recent = SessionFile(
            session: "recent", ts: ISODate.from(now.addingTimeInterval(-3_599)), event: .done
        )
        let old = SessionFile(
            session: "old", ts: ISODate.from(now.addingTimeInterval(-3_601)), event: .done
        )

        XCTAssertEqual(
            SessionPresentation.displayState(for: Slot(id: "recent", file: recent), now: now),
            .done
        )
        XCTAssertEqual(
            SessionPresentation.displayState(for: Slot(id: "old", file: old), now: now),
            .ready
        )
    }

    func testBuildsDeterministicTitleFromFirstPrompt() {
        XCTAssertEqual(
            SessionPresentation.title(from: "Hey, can you fix the login button alignment? More details follow."),
            "Fix the login button alignment?"
        )
    }
    func testCleansMarkdownLinksAndFormattingNoise() {
        XCTAssertEqual(
            SessionPresentation.summary(
                "**Implemented** the alias foundation in [Prefs.swift](/Users/me/perch/Prefs.swift).",
                event: .done
            ),
            "Implemented the alias foundation in Prefs.swift"
        )
    }

    func testDropsConversationalAcknowledgmentAndExtraSentences() {
        XCTAssertEqual(
            SessionPresentation.summary(
                "Yes. This will give you the key information you need. More explanation follows.",
                event: .idle
            ),
            "This will give you the key information you need"
        )
    }

    func testTurnsAUserQuestionIntoACompactTaskPhrase() {
        XCTAssertEqual(
            SessionPresentation.summary(
                "Can you improve the summaries without using an LLM?",
                event: .working
            ),
            "Improve the summaries without using an LLM?"
        )
    }

    func testGenericEmitterTextUsesTruthfulStateFallback() {
        XCTAssertEqual(
            SessionPresentation.summary("turn complete, awaiting input", event: .idle),
            "Ready for your next prompt"
        )
        XCTAssertEqual(
            SessionPresentation.summary("running todo", event: .working),
            "Working on your request"
        )
        XCTAssertEqual(
            SessionPresentation.summary("Claude is waiting for your input", event: .needsInput),
            "Waiting for your input"
        )
        XCTAssertEqual(
            SessionPresentation.summary("Hi there! 👋 What can I help you with today?", event: .idle),
            "Ready for your next prompt"
        )
    }

    func testKeepsFailureReasonInsteadOfReplacingIt() {
        XCTAssertEqual(
            SessionPresentation.summary("Build command exited 1", event: .failed),
            "Build command exited 1"
        )
    }

    func testDropsApologyWhenTheFollowingSentenceHasUsefulContext() {
        XCTAssertEqual(
            SessionPresentation.summary(
                "Fixed — that was my fault. In the recent dead-CSS cleanup, the rule that *hides* the rail changed.",
                event: .idle
            ),
            "In the recent dead-CSS cleanup, the rule that hides the rail changed"
        )
    }
}
