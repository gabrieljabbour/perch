import Foundation
import SwiftUI

/// ASE wire strings matter — these raw values ARE the protocol (see spec/ASE.md).
enum SessionEvent: String, Codable {
    case spawned, working, idle
    case needsInput = "needs_input"
    case blocked, done, failed, ended
}

enum AttentionPriority: String, Codable {
    case low, med, high
}

/// v2 (DESIGN-V2 §1): a need is either a quick confirm or an open question.
/// Registry files missing `kind` decode as .confirm — cheapest interaction wins by default.
enum AttentionKind: String, Codable {
    case confirm, question
}

struct Attention: Codable {
    var priority: AttentionPriority
    var kind: AttentionKind
    var expires: String?

    init(priority: AttentionPriority, kind: AttentionKind = .confirm, expires: String? = nil) {
        self.priority = priority
        self.kind = kind
        self.expires = expires
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        priority = try c.decode(AttentionPriority.self, forKey: .priority)
        kind = try c.decodeIfPresent(AttentionKind.self, forKey: .kind) ?? .confirm
        expires = try c.decodeIfPresent(String.self, forKey: .expires)
    }
}

/// Where a session physically lives, so a click can focus it (ASE v1.1, optional).
///
/// Every field is optional and decoding NEVER throws: a malformed handle must mean
/// "no handle", not a dropped session. An absent handle is the normal case — most
/// emitters cannot know, and inventing one is worse than having none.
struct Handle: Codable {
    enum Kind: String, Codable {
        case iterm2, tmux, vscode, wezterm, kitty, tty
        case appleTerminal = "apple-terminal"
    }

    var kind: Kind?
    var id: String?
    var tty: String?
    var pid: Int?
    var host: String?
    /// `reported` = the emitter ran inside that terminal. `derived` = inferred by
    /// process inspection, so one failure is reason to stop trusting it.
    var confidence: String?

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        kind = try? c.decodeIfPresent(Kind.self, forKey: .kind)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        tty = try? c.decodeIfPresent(String.self, forKey: .tty)
        pid = try? c.decodeIfPresent(Int.self, forKey: .pid)
        host = try? c.decodeIfPresent(String.self, forKey: .host)
        confidence = try? c.decodeIfPresent(String.self, forKey: .confidence)
    }

    /// Handles are machine-local; a session on another host is not focusable.
    ///
    /// Compared on the short name, case-insensitively: emitters use `hostname` while
    /// ProcessInfo reports the Bonjour form, and they differ in case and domain often
    /// enough that a literal `==` silently disabled every liveness check.
    var isLocal: Bool {
        guard let host, !host.isEmpty else { return true }
        func short(_ s: String) -> String {
            (s.split(separator: ".").first.map(String.init) ?? s).lowercased()
        }
        return short(host) == short(ProcessInfo.processInfo.hostName)
    }

    /// Is the process that owns this terminal still alive?
    ///
    /// This is the only *honest* liveness signal Perch has. Harnesses die without
    /// emitting `ended` — a closed tab, a kill, a crash — and until now that left
    /// the tile on the rail until a timeout expired. `kill(pid, 0)` answers the
    /// question directly. nil = unknown, which must never be treated as dead.
    var processAlive: Bool? {
        guard let pid, pid > 0, isLocal else { return nil }
        if kill(pid_t(pid), 0) == 0 { return true }
        return errno == ESRCH ? false : nil      // EPERM = alive but not ours
    }
}

/// One registry file (~/.agents/sessions/<session>.json) = latest state of one session.
struct SessionFile: Codable {
    var v: Int = 1
    var session: String
    var agent: String = "unknown"
    var parent: String? = nil
    var project: String = ""
    var cwd: String = ""
    var ts: String = ""
    var event: SessionEvent
    var summary: String = ""
    var artifact: String? = nil
    var attention: Attention? = nil
    /// ASE v1.1, optional. Absent for every v1.0 emitter, and that is fine.
    var handle: Handle? = nil

    /// Same session, re-stated as a different event. Used by the consumer-side
    /// staleness rule (SessionStore.abandonedAfter) to retire entries whose
    /// emitter died without ever sending `ended`. Never written back to disk —
    /// the registry belongs to the emitter.
    func replacingEvent(_ newEvent: SessionEvent, summary newSummary: String) -> SessionFile {
        var copy = self
        copy.event = newEvent
        copy.summary = newSummary
        copy.attention = Attention(priority: .low)
        return copy
    }
}

enum ISODate {
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let frac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static func parse(_ s: String) -> Date? { plain.date(from: s) ?? frac.date(from: s) }
    static func from(_ d: Date) -> String { plain.string(from: d) }
    static func now() -> String { plain.string(from: Date()) }
}

/// v2 palette: confirm sits in amber, questions push deeper, failures are
/// vermillion — leaving red free and letting waiting-time carry escalation.
enum Palette {
    /// Electric system-adjacent blue: active work should read clearly against
    /// Perch's near-black bezel instead of looking like a disabled control.
    static let working    = Color(red: 0.08, green: 0.56, blue: 1.00)
    static let confirm    = Color(hue: 44/360, saturation: 0.70, brightness: 1.00) // ~#FFC94D
    static let question   = Color(hue: 35/360, saturation: 1.00, brightness: 1.00) // ~#FF9F0A
    static let vermillion = Color(hue: 14/360, saturation: 0.73, brightness: 0.89) // ~#E2603C
    /// A completion inside the one-hour acknowledgement window.
    static let done       = Color(red: 0.20, green: 0.75, blue: 0.40)
    /// Ready/idle, and a completion older than the window.
    static let calm       = Color.gray.opacity(0.55)
    /// A closed conversation.
    static let ended      = Color.gray.opacity(0.40)
    static let spawned    = Color(red: 0.55, green: 0.45, blue: 0.95)

    /// The greeting's colour legend reads from the same constants the cubes are
    /// painted with (`TileView.color(for:)`), so a palette change can never leave
    /// the tour teaching the wrong colours.
    static func legend(for state: SessionDisplayState) -> Color {
        switch state {
        case .working:                    return working
        case .needsApproval, .needsAnswer: return confirm
        case .blocked, .failed:           return vermillion
        case .done:                       return done
        case .ready:                      return calm
        case .starting:                   return spawned
        case .ended:                      return ended
        }
    }
}

/// A rail slot: position is fixed for the session's lifetime.
/// `file == nil` renders as an empty gap — slots are NEVER compacted.
struct Slot: Identifiable {
    let id: String
    var file: SessionFile? = nil
    var endedAt: Date? = nil
    var snoozedUntil: Date? = nil
    var dismissed: Bool = false
    var emphasisNeedsInput: Bool = false
    var emphasisFailed: Bool = false

    /// Live = has a registry file and hasn't ended.
    var isLive: Bool { file != nil && file?.event != .ended }

    /// A `working` state without fresh evidence for 90s is stale. Transcript
    /// adapters refresh their ASE timestamp only while the transcript advances;
    /// Claude's hooks refresh on lifecycle events. Stale is still visible, but
    /// must not look as vivid as work with current evidence.
    var isStaleWorking: Bool {
        guard let f = file, f.event == .working, let t = ISODate.parse(f.ts) else { return false }
        return Date().timeIntervalSince(t) > 90
    }
}
