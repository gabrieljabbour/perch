import AppKit

/// Focusing the real terminal a session lives in — the one place Perch is allowed to
/// steal focus, because the user clicked.
///
/// Design rule that shapes everything here: **never a silent no-op.** A jump
/// affordance that does nothing is the trust-collapse failure the whole product is
/// built to avoid (PROJECT.md §5) — twice and the feature is dead to the user. So the
/// ladder always ends somewhere honest, and every outcome is reported:
///
///   1. the exact handle (iTerm2 session GUID, Terminal tab tty, tmux pane, …)
///   2. a tty scan across the terminals we know how to ask
///   3. raise the GUI app that owns handle.pid
///   4. copy the cwd to the clipboard and SAY SO
///
/// Never spawns a terminal and never `tmux attach`es: spawning is deciding, and
/// Perch organises rather than decides (PROJECT.md §6).
enum FocusResult {
    case focused(String)
    /// Something happened, but less than asked — e.g. VS Code can be raised by
    /// workspace but its terminal panel is not addressable.
    case degraded(String)
    /// Nothing could be done. Always carries what the user should do instead.
    case unavailable(String)

    var message: String {
        switch self {
        case .focused(let m), .degraded(let m), .unavailable(let m): return m
        }
    }

    var succeeded: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

@MainActor
enum FocusEngine {

    static func focus(handle: Handle?, cwd: String, project: String,
                      sessionID: String = "", agent: String = "") -> FocusResult {
        if let handle, !handle.isLocal {
            return .unavailable("\(project) is on \(handle.host ?? "another host") — not focusable")
        }

        // Rung 1: the exact handle.
        if let handle, let kind = handle.kind {
            switch kind {
            case .iterm2:
                if let id = handle.id, focusITerm2(sessionID: id) {
                    return .focused("focused \(project) in iTerm2")
                }
            case .appleTerminal:
                if let tty = handle.tty, focusAppleTerminal(tty: tty) {
                    return .focused("focused \(project) in Terminal")
                }
                // Early Perch hook versions captured TERM_SESSION_ID but not the
                // tty. Resolve that stable id from the environment of the live
                // Claude process at click time, so existing cubes remain useful.
                if let id = handle.id,
                   let tty = ttyForTerminalSessionID(id),
                   focusAppleTerminal(tty: tty) {
                    return .focused("focused \(project) in Terminal")
                }
            case .tmux:
                if let id = handle.id { return focusTmux(target: id, project: project) }
            case .vscode:
                if openURL("vscode://file/\(handle.id ?? cwd)") {
                    return .degraded("raised VS Code — it cannot focus a terminal panel")
                }
            case .wezterm, .kitty, .tty:
                break                       // handled by the tty scan below
            }
        }

        // Rung 2: we know the device, just not which app owns the tab.
        if let tty = handle?.tty {
            if focusAppleTerminal(tty: tty) { return .focused("focused \(project) in Terminal") }
            if focusITerm2(tty: tty) { return .focused("focused \(project) in iTerm2") }
        }

        // Rung 3: raise whatever GUI app owns the process.
        if let pid = handle?.pid, raiseApp(owning: pid) {
            return .degraded("raised the app holding \(project) — couldn't find the tab")
        }

        // Native app conversations have no terminal handle. The installed
        // ChatGPT/Codex app registers an exact thread route; Claude Desktop does
        // not expose an exact local-session route, so its honest fallback is to
        // raise the app rather than pretending a clipboard copy opened the chat.
        if let url = nativeConversationURL(agent: agent, sessionID: sessionID), openURL(url.absoluteString) {
            return .focused("opened \(project) in ChatGPT")
        }
        if AgentIdentity(agent) == .claude,
           agent.lowercased().contains("desktop"),
           activateApplication(bundleIdentifier: "com.anthropic.claudefordesktop") {
            return .degraded("opened Claude Desktop — select \(project) from Recents")
        }

        // Rung 4: the click still accomplishes something.
        if !cwd.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(cwd, forType: .string)
            return .unavailable("no handle — copied \(cwd) to the clipboard")
        }
        return .unavailable("nothing to focus for \(project)")
    }

    static func nativeConversationURL(agent: String, sessionID: String) -> URL? {
        guard agent.lowercased() == "codex", !sessionID.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "codex"
        components.host = "threads"
        components.path = "/\(sessionID)"
        return components.url
    }

    // MARK: - iTerm2

    /// Matched on the session GUID, which survives dragging a tab to another window.
    private static func focusITerm2(sessionID: String) -> Bool {
        run(script: """
        tell application id "com.googlecode.iterm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if id of s is "\(escape(sessionID))" then
                  select w
                  select t
                  select s
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
          end repeat
        end tell
        return "no"
        """) == "ok"
    }

    private static func focusITerm2(tty: String) -> Bool {
        run(script: """
        tell application id "com.googlecode.iterm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if tty of s is "\(escape(tty))" then
                  select w
                  select t
                  select s
                  activate
                  return "ok"
                end if
              end repeat
            end repeat
          end repeat
        end tell
        return "no"
        """) == "ok"
    }

    // MARK: - Apple Terminal

    /// Terminal exposes no session id, only a per-tab `tty` — which is precisely why
    /// `handle.tty` is a first-class field in the spec rather than a fallback.
    private static func focusAppleTerminal(tty: String) -> Bool {
        run(script: """
        tell application "Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(escape(tty))" then
                set selected of t to true
                set index of w to 1
                activate
                return "ok"
              end if
            end repeat
          end repeat
        end tell
        return "no"
        """) == "ok"
    }

    /// Compatibility bridge for registry entries written before hook handles
    /// included a tty/pid. `TERM_SESSION_ID` is inherited by the Claude process;
    /// matching it is exact, and this work only happens after an explicit click.
    private static func ttyForTerminalSessionID(_ sessionID: String) -> String? {
        guard let rows = shell("/bin/ps", ["-axo", "pid=,tty=,comm="]) else { return nil }
        for line in rows.split(separator: "\n") {
            let fields = line.split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
            guard fields.count == 3,
                  let pid = Int(fields[0]),
                  fields[2].lowercased().contains("claude") else { continue }
            guard let env = shell("/bin/ps", ["eww", "-p", String(pid), "-o", "command="]),
                  env.contains("TERM_SESSION_ID=\(sessionID)") else { continue }
            let raw = String(fields[1])
            if raw.hasPrefix("/dev/") { return raw }
            if raw.hasPrefix("tty") { return "/dev/" + raw }
            return "/dev/tty" + raw
        }
        return nil
    }

    // MARK: - tmux

    /// Switches the attached client, then recurses to raise the terminal hosting it.
    /// If nothing is attached the pane genuinely cannot be shown, and saying so is
    /// better than attaching one (that would be Perch deciding).
    private static func focusTmux(target: String, project: String) -> FocusResult {
        let parts = target.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return .unavailable("malformed tmux handle") }
        let socket = parts[0], pane = parts[1]

        guard let clients = shell("/usr/bin/env",
                                  ["tmux", "-S", socket, "list-clients", "-F", "#{client_tty}"]),
              !clients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .unavailable("tmux pane exists but no client is attached")
        }
        _ = shell("/usr/bin/env", ["tmux", "-S", socket, "switch-client", "-t", pane])
            ?? shell("/usr/bin/env", ["tmux", "-S", socket, "select-pane", "-t", pane])

        let clientTTY = clients.split(separator: "\n").first.map(String.init) ?? ""
        if !clientTTY.isEmpty {
            if focusAppleTerminal(tty: clientTTY) || focusITerm2(tty: clientTTY) {
                return .focused("focused \(project) in tmux")
            }
        }
        return .degraded("switched the tmux pane — couldn't raise its terminal")
    }

    // MARK: - Primitives

    private static func raiseApp(owning pid: Int) -> Bool {
        // The agent's pid is a shell, not an app, so walk up to something with a UI.
        var current = pid
        for _ in 0..<24 {
            if let app = NSRunningApplication(processIdentifier: pid_t(current)),
               app.activationPolicy == .regular {
                return app.activate(options: [.activateAllWindows])
            }
            guard let out = shell("/bin/ps", ["-o", "ppid=", "-p", String(current)]),
                  let parent = Int(out.trimmingCharacters(in: .whitespaces)), parent > 1
            else { return false }
            current = parent
        }
        return false
    }

    private static func openURL(_ s: String) -> Bool {
        guard let url = URL(string: s) else { return false }
        return NSWorkspace.shared.open(url)
    }

    private static func activateApplication(bundleIdentifier: String) -> Bool {
        if let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        ).first {
            return running.activate(options: [.activateAllWindows])
        }
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) else { return false }
        // openApplication is async — reporting success before it completes lies
        // (L-APP-16). Callers run off-main now, so we can await the outcome.
        let sem = DispatchSemaphore(value: 0)
        var launchError: Error?
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
            launchError = error
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10)
        return launchError == nil
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// AppleScript, with the one error that matters called out by name.
    ///
    /// -1743 is "not authorised to send Apple events": macOS shows an Automation
    /// prompt the first time, and if the user misses or denies it every click becomes
    /// a silent no-op. Reporting it as a permission problem — with where to fix it —
    /// is the difference between a feature that looks broken and one that tells you
    /// what it needs.
    private static func run(script: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            if code == -1743 {
                lastPermissionError = "allow Perch to control your terminal: "
                    + "System Settings ▸ Privacy & Security ▸ Automation"
            }
            return nil
        }
        return result?.stringValue
    }

    /// Set when AppleScript is blocked by TCC, so the UI can say what to do about it.
    static var lastPermissionError: String?

    private static func shell(_ launchPath: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = pipe
        p.standardError = errPipe
        do { try p.run() } catch { return nil }
        // Drain BOTH pipes concurrently (H-APP-3): a child emitting >~64KB of stderr
        // blocks until someone reads it — if we only read stdout the child never
        // exits and this never returns. Always off-main from open()/resume().
        var data = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            _ = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        p.waitUntilExit()
        group.wait()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
