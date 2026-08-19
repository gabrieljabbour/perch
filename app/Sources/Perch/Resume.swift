import AppKit

/// Explicitly resumes a closed conversation after the user clicks Resume.
/// Unlike FocusEngine this is allowed to create a Terminal tab, because that is
/// the requested action rather than an automatic organizer decision.
@MainActor
enum ResumeEngine {
    static func command(for session: HistoricalSession) -> String? {
        guard !session.id.isEmpty, !session.cwd.isEmpty else { return nil }
        let cwd = shellQuote(session.cwd)
        let id = shellQuote(session.id)
        switch session.source {
        case .claude: return "cd \(cwd) && claude --resume \(id)"
        case .claudeDesktop: return nil
        case .codex: return "codex -C \(cwd) resume \(id)"
        case .amplifier: return "cd \(cwd) && amplifier resume \(id)"
        }
    }

    static func resume(_ session: HistoricalSession) -> FocusResult {
        guard session.resumable else { return .unavailable("the saved transcript is unavailable") }
        if session.source == .codex, session.nativeApp == true {
            return FocusEngine.focus(handle: nil, cwd: session.cwd, project: session.project,
                                     sessionID: session.id, agent: "codex")
        }
        if session.source == .claudeDesktop {
            if let running = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.anthropic.claudefordesktop"
            ).first, running.activate(options: [.activateAllWindows]) {
                return .degraded("opened Claude Desktop — select \(session.title ?? session.project) from Recents")
            }
            guard let app = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.anthropic.claudefordesktop"
            ) else { return .unavailable("Claude Desktop is not installed") }
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
            return .degraded("opened Claude Desktop — select \(session.title ?? session.project) from Recents")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: session.cwd, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .unavailable("project folder is unavailable: \(session.cwd)")
        }
        guard let command = command(for: session) else {
            return .unavailable("this saved session has incomplete resume information")
        }
        let executable: String
        switch session.source {
        case .claude: executable = "claude"
        case .claudeDesktop: return .unavailable("Claude Desktop could not be opened")
        case .codex: executable = "codex"
        case .amplifier: executable = "amplifier"
        }
        guard executableExists(executable) else {
            return .unavailable("\(executable) is not installed or is not on your shell PATH")
        }

        let script = """
        tell application "Terminal"
          activate
          do script "\(appleScriptEscape(command))"
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int
            if code == -1743 {
                return .unavailable("allow Perch to control Terminal in System Settings ▸ Privacy & Security ▸ Automation")
            }
            return .unavailable("Terminal could not resume this session")
        }
        return .focused("resuming \(session.project) in Terminal")
    }

    private static func executableExists(_ name: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", "command -v \(shellQuote(name)) >/dev/null 2>&1"]
        do { try process.run(); process.waitUntilExit(); return process.terminationStatus == 0 }
        catch { return false }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
