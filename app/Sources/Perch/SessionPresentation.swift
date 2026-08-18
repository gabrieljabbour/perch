import Foundation

/// The stable, product-facing buckets used to explain a session without exposing
/// ASE's wire-level event names. This is presentation only: it must not reorder
/// slots or decide which needs belong in SessionStore's attention queue.
enum SessionDisplayGroup: Equatable {
    case needsYou
    case problem
    case working
    case ready
    case done
    case inactive

    var title: String {
        switch self {
        case .needsYou: return "Needs you"
        case .problem: return "Problems"
        case .working: return "Working"
        case .ready: return "Ready"
        case .done: return "Done"
        case .inactive: return "Inactive"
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

    /// Compact text used in cards and, later, the unified detail surface.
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
/// Keeping this translation in one place prevents the rail and cards from slowly
/// developing different names for the same session.
enum SessionPresentation {
    static func displayState(for slot: Slot) -> SessionDisplayState {
        guard let file = slot.file else { return .ended }
        switch file.event {
        case .spawned: return .starting
        case .working: return .working(stale: slot.isStaleWorking)
        case .idle: return .ready
        case .needsInput:
            return file.attention?.kind == .question ? .needsAnswer : .needsApproval
        case .blocked: return .blocked
        case .done: return .done
        case .failed: return .failed
        case .ended: return .ended
        }
    }

    static func agentName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "claude", "claude-code": return "Claude Code"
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
        if !reported.isEmpty {
            let leaf = URL(fileURLWithPath: reported).lastPathComponent
            return leaf.isEmpty ? reported : leaf
        }
        let leaf = URL(fileURLWithPath: cwd).lastPathComponent
        return leaf.isEmpty ? "Untitled session" : leaf
    }

    static func compactPath(_ cwd: String) -> String {
        guard !cwd.isEmpty else { return "Folder unavailable" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if cwd == home { return "~" }
        if cwd.hasPrefix(home + "/") { return "~" + cwd.dropFirst(home.count) }
        return cwd
    }

    static func summary(_ raw: String, event: SessionEvent) -> String {
        let clean = raw.split(whereSeparator: \Character.isWhitespace).joined(separator: " ")
        if !clean.isEmpty { return clean }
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
}
