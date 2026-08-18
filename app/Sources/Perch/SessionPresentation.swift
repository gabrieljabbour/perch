import Foundation

/// Honest, human-friendly labels derived only from fields ASE actually reports.
/// Keeping this translation in one place prevents the rail and cards from slowly
/// developing different names for the same session.
enum SessionPresentation {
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
