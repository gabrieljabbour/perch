import Foundation

/// "Hide until I reach for it", as a pure decision.
///
/// The behaviour is entirely about TIME — reveal now, expand a moment later, and never
/// hide something that is waiting on the user — and time-based behaviour buried in a
/// 15Hz polling method next to `NSAnimationContext` calls cannot be tested at all. So
/// the decision lives here, takes `now` as an argument, and `RailWindow` does nothing
/// but apply it.
enum RevealPolicy {
    /// How long the cursor must sit in the edge zone before a hidden island expands.
    ///
    /// Reveal is immediate — the user is already looking at that spot, and any delay
    /// reads as broken. Expansion waits, or a cursor crossing the edge on its way to a
    /// scrollbar throws the whole roster open. 0.35s is deliberately LONGER than the
    /// 0.25s collapse grace: if it were shorter, a cursor wobbling on the boundary
    /// could drive reveal -> expand -> collapse in a loop.
    static let dwell: TimeInterval = 0.35

    static let fadeIn: TimeInterval = 0.12
    static let fadeOut: TimeInterval = 0.16

    struct Decision: Equatable {
        /// Panel alpha to apply. 0 only ever happens with the setting on.
        let alpha: CGFloat
        /// Whether the island may open its overview yet.
        let mayExpand: Bool
        /// When the cursor entered the zone, carried forward for the next poll.
        let revealedAt: Date?
        let fadeDuration: TimeInterval
    }

    static func decide(hideUntilHover: Bool, inside: Bool, attentionWaiting: Bool,
                       pinned: Bool, revealedAt: Date?, now: Date) -> Decision {
        // Setting off: the island is simply always visible, and hover behaves as it
        // always did. Nothing here may leak into that path.
        guard hideUntilHover else {
            return Decision(alpha: 1, mayExpand: true, revealedAt: nil,
                            fadeDuration: fadeIn)
        }

        // Attention and pinned surfaces override the setting. A session that is waiting
        // on the user is a debt, and hiding a debt is the one thing this app must never
        // do; a pinned surface means the user is reading something.
        let mustShow = attentionWaiting || pinned
        guard inside || mustShow else {
            return Decision(alpha: 0, mayExpand: false, revealedAt: nil,
                            fadeDuration: fadeOut)
        }

        let entered = revealedAt ?? now
        // Something that must show may open at once — waiting 0.35s to show a debt
        // would be the setting quietly costing the user information.
        let mayExpand = mustShow || now.timeIntervalSince(entered) >= dwell
        return Decision(alpha: 1, mayExpand: mayExpand, revealedAt: entered,
                        fadeDuration: fadeIn)
    }
}
