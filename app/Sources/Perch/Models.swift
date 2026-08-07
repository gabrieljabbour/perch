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
    static let confirm    = Color(hue: 44/360, saturation: 0.70, brightness: 1.00) // ~#FFC94D
    static let question   = Color(hue: 35/360, saturation: 1.00, brightness: 1.00) // ~#FF9F0A
    static let vermillion = Color(hue: 14/360, saturation: 0.73, brightness: 0.89) // ~#E2603C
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

    /// Claude Code hooks have no heartbeat: a `working` state older than 90s is stale.
    /// Stale is shown dimmed — we never silently trust it.
    var isStaleWorking: Bool {
        guard let f = file, f.event == .working, let t = ISODate.parse(f.ts) else { return false }
        return Date().timeIntervalSince(t) > 90
    }
}
