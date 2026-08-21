import Foundation

/// The stable, product-facing buckets used to explain a session without exposing
/// ASE's wire-level event names. This is presentation only: it must not reorder
/// slots or decide which needs belong in SessionStore's attention queue.
enum SessionDisplayGroup: Equatable {
    case pinned
    case needsYou
    case problem
    case working
    case ready
    case done
    case inactive
    case recentlyClosed

    var title: String {
        switch self {
        case .pinned: return "Pinned"
        case .needsYou: return "Needs you"
        case .problem: return "Problems"
        case .working: return "Working"
        case .ready: return "Ready"
        case .done: return "Done"
        case .inactive: return "Inactive"
        case .recentlyClosed: return "Recently closed"
        }
    }
}

/// One semantic state for every native presentation surface. Associated values
/// keep distinctions that matter to the user while leaving color and icon choices
/// to the views.
enum SessionDisplayState: Equatable {
    case starting
    case working(stale: Bool)
    case ready
    case needsApproval
    case needsAnswer
    case blocked
    case done
    case failed
    case ended

    var group: SessionDisplayGroup {
        switch self {
        case .needsApproval, .needsAnswer: return .needsYou
        case .blocked, .failed: return .problem
        case .starting, .working: return .working
        case .ready: return .ready
        case .done: return .done
        case .ended: return .inactive
        }
    }

    /// Compact text shared by the overview and unified detail surface.
    var statusLabel: String {
        switch self {
        case .starting: return "starting"
        case .working(let stale): return stale ? "working · stale" : "working"
        case .ready: return "ready"
        case .needsApproval: return "needs approval"
        case .needsAnswer: return "needs an answer"
        case .blocked: return "blocked"
        case .done: return "done"
        case .failed: return "failed"
        case .ended: return "ended"
        }
    }

    var needsHuman: Bool {
        switch self {
        case .needsApproval, .needsAnswer: return true
        default: return false
        }
    }
}

/// Honest, human-friendly labels derived only from fields ASE actually reports.
/// Keeping this translation in one place prevents the rail surfaces from slowly
/// developing different names for the same session.
enum SessionPresentation {
    /// Green is a recent completion acknowledgement, not a permanent session
    /// identity. After one hour an open completed conversation becomes calm gray
    /// "ready" while retaining its summary and exact conversation history.
    static let recentCompletionDuration: TimeInterval = 60 * 60

    static func isRecentCompletion(_ file: SessionFile, now: Date = Date()) -> Bool {
        guard file.event == .done, let timestamp = ISODate.parse(file.ts) else { return false }
        return now.timeIntervalSince(timestamp) < recentCompletionDuration
    }

    static func displayState(for slot: Slot, now: Date = Date()) -> SessionDisplayState {
        guard let file = slot.file else { return .ended }
        switch file.event {
        case .spawned: return .starting
        case .working: return .working(stale: slot.isStaleWorking)
        case .idle: return .ready
        case .needsInput:
            return file.attention?.kind == .question ? .needsAnswer : .needsApproval
        case .blocked: return .blocked
        case .done: return isRecentCompletion(file, now: now) ? .done : .ready
        case .failed: return .failed
        case .ended: return .ended
        }
    }

    static func agentName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "claude", "claude-code": return "Claude Code"
        case "claude-desktop", "claude-app": return "Claude Desktop"
        case "codex": return "Codex"
        case "amplifier": return "Amplifier"
        case "ase-wrap": return "Wrapped agent"
        case "", "unknown": return "Unknown agent"
        default:
            return raw
                .replacingOccurrences(of: "-", with: " ")
                .split(separator: " ")
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: " ")
        }
    }

    static func projectName(project: String, cwd: String) -> String {
        let reported = project.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reported.isEmpty, !isHomeLeaf(reported) {
            let leaf = URL(fileURLWithPath: reported).lastPathComponent
            return leaf.isEmpty ? reported : leaf
        }
        // A session started in $HOME must not be named after the account. The owner's
        // rail showed "GabrielJabbour" as a session title, which says nothing about the
        // session and quietly puts their name on screen in every screenshot.
        if isHomeLeaf(cwd) || isHomeLeaf(reported) { return "Home folder" }
        let leaf = URL(fileURLWithPath: cwd).lastPathComponent
        return leaf.isEmpty ? "Untitled session" : leaf
    }

    /// True when the path IS the home directory (not merely inside it).
    private static func isHomeLeaf(_ path: String) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == home || trimmed == "~" { return true }
        // Some emitters report only the leaf, so compare that too — an account name is
        // never a useful project name.
        return !trimmed.isEmpty && trimmed == URL(fileURLWithPath: home).lastPathComponent
    }

    static func compactPath(_ cwd: String) -> String {
        guard !cwd.isEmpty else { return "Folder unavailable" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if cwd == home { return "~" }
        if cwd.hasPrefix(home + "/") { return "~" + cwd.dropFirst(home.count) }
        return cwd
    }

    static func summary(_ raw: String, event: SessionEvent) -> String {
        let clean = cleanedSummary(raw)
        if !clean.isEmpty, !isGenericSummary(clean) {
            return limited(clean, to: 120)
        }
        switch event {
        case .spawned: return "Waiting for the first update"
        case .working: return "Working on your request"
        case .idle: return "Ready for your next prompt"
        case .needsInput: return "Waiting for your input"
        case .blocked: return "Waiting on something outside this session"
        case .done: return "Turn complete"
        case .failed: return "The last task failed"
        case .ended: return "Session ended"
        }
    }

    /// A compact deterministic title for tools that have not generated one of
    /// their own. Still no network request, and still no claim to understand later
    /// work — but no longer "whatever the first prompt happened to be".
    static func title(from raw: String) -> String? {
        let clean = cleanedSummary(TitleQuality.stripScaffolding(raw))
        guard !clean.isEmpty, !isGenericSummary(clean) else { return nil }
        return limited(clean, to: 48)
    }

    /// The best title among the user's first few prompts.
    ///
    /// Scoring rather than first-non-empty is what keeps harness wrapper text, bare
    /// greetings, pasted stack traces and "continue" out of the rail — every one of
    /// which has been the visible name of a real session on the owner's machine.
    static func bestTitle(from prompts: [String], project: String, cwd: String) -> String? {
        TitleQuality.bestTitle(
            from: prompts,
            projectName: projectName(project: project, cwd: cwd),
            clean: { raw in
                let clean = cleanedSummary(raw)
                guard !clean.isEmpty, !isGenericSummary(clean) else { return nil }
                return clean
            },
            limit: { limited($0, to: 48) })
    }

    /// Deterministic cleanup for summaries sourced from terminal transcripts.
    /// It removes presentation syntax and conversational filler, but never tries
    /// to infer work that the emitter did not actually report.
    private static func cleanedSummary(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(
                of: #"\u{001B}\[[0-?]*[ -/]*[@-~]"#,
                with: "",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"!\[([^\]]*)\]\([^)]+\)"#,
                with: "$1",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"\[([^\]]+)\]\([^)]+\)"#,
                with: "$1",
                options: .regularExpression
            )
            .replacingOccurrences(of: "```", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "*", with: "")

        text = text
            .replacingOccurrences(
                of: #"(?m)^\s*(?:[-*•]|\d+[.)])\s+"#,
                with: "",
                options: .regularExpression
            )
            .split(whereSeparator: \Character.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let removableOpeners = [
            "yes.", "yes,", "sure.", "sure,", "done.", "done,",
            "great.", "great,", "okay.", "okay,", "ok.", "ok,",
            "fixed — that was my fault.", "fixed - that was my fault."
        ]
        var removed = true
        while removed {
            removed = false
            let lower = text.lowercased()
            for opener in removableOpeners where lower.hasPrefix(opener + " ") {
                text = String(text.dropFirst(opener.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                removed = true
                break
            }
        }

        text = text.replacingOccurrences(
            of: #"(?i)^(?:summary|update|status)\s*:\s*"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)^here(?:'|’)s what (?:i|we) (?:did|changed)\s*:\s*"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)^(?:hi|hey|hello)[,!]\s+"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)^(?:can|could|would) you\s+"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)^(?:please|i want you to|go ahead and)\s+"#,
            with: "",
            options: .regularExpression
        )

        // A short leading acknowledgment is rarely the useful sentence. After
        // removing it above, keep the first actual sentence and discard lists,
        // implementation dumps, and terminal chatter that follow it.
        if let end = text.range(of: #"[.!?](?=\s)"#, options: .regularExpression) {
            text = String(text[..<end.upperBound])
        }

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".,;:".contains(last) {
            text.removeLast()
        }
        guard let first = text.first else { return "" }
        return first.uppercased() + text.dropFirst()
    }

    private static func isGenericSummary(_ text: String) -> Bool {
        let normalized = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let generic: Set<String> = [
            "working", "working on prompt", "running tool", "running todo",
            "session started", "session ended", "session closed",
            "session open, awaiting input", "turn complete, awaiting input",
            "waiting for next instruction", "finished current task",
            "needs your input", "claude is waiting for your input",
            "hi", "hello", "hi there"
        ]
        return generic.contains(normalized.trimmingCharacters(in: CharacterSet(charactersIn: ".!? 👋")))
            || normalized.contains("what can i help you with")
    }

    private static func limited(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let prefix = String(text.prefix(limit - 1))
        if let space = prefix.lastIndex(of: " "), prefix.distance(from: space, to: prefix.endIndex) < 24 {
            return String(prefix[..<space]) + "…"
        }
        return prefix + "…"
    }
}
