import SwiftUI

/// One 24px rail tile. Color + icon carry state; motion is ONE-SHOT only
/// (needs_input pulse, failed flash) and consumed so it never replays.
/// v2: needs split into confirm (amber ✓-circle) vs question (deep-amber ?);
/// blocked/failed are vermillion; a thin arc fills around a QUEUED needs tile
/// from 2min → 10min waited (waiting does the alarming, not the tile).
struct TileView: View {
    let slot: Slot
    let now: Date            // store heartbeat — drives the waiting arc
    let queued: Bool         // in the attention queue right now (not snoozed/dismissed/low)
    let pinned: Bool
    let onTap: () -> Void
    let consumeEmphasis: () -> Void

    @ObservedObject private var prefs = Prefs.shared
    @State private var pulsing = false
    @State private var flash: Double = 0.0

    /// The emphasis pulse and the failure flash are ONE-SHOT and must always return
    /// to rest. They are driven by `.task(id:)` rather than a detached timer: SwiftUI
    /// cancels the task when the tile disappears or the flag flips, and because the
    /// sleep is `try?`-swallowed the reset line runs on the cancellation path too. A
    /// detached `asyncAfter` had no such guarantee — if its reset was ever missed the
    /// cube stayed visibly enlarged with nothing left to put it back.

    var body: some View {
        Group {
            if let f = slot.file {
                tile(f)
            } else {
                Color.clear   // ended session: keep the hole, never compact
            }
        }
        .frame(width: 24, height: 24)
        .scaleEffect(pulsing ? 1.15 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: pulsing)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.red.opacity(flash))
        )
        .overlay {
            if pinned, slot.file != nil {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(red: 0.63, green: 0.51, blue: 1.0).opacity(0.9), lineWidth: 1.5)
                    .padding(-3)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if slot.file != nil { onTap() }
        }
        // consumeEmphasis() comes LAST, after the motion has played. These tasks are
        // keyed on the very flag it clears, so consuming first flipped the id, which
        // cancelled the task mid-sleep and swallowed the whole pulse.
        .task(id: slot.emphasisNeedsInput) {
            guard slot.emphasisNeedsInput else { return }
            pulsing = true
            try? await Task.sleep(nanoseconds: 150_000_000)
            pulsing = false
            consumeEmphasis()
        }
        .task(id: slot.emphasisFailed) {
            guard slot.emphasisFailed else { return }
            withAnimation(.easeOut(duration: 0.12)) { flash = 0.55 }
            try? await Task.sleep(nanoseconds: 300_000_000)
            withAnimation(.easeOut(duration: 0.25)) { flash = 0 }
            consumeEmphasis()
        }
    }

    @ViewBuilder
    private func tile(_ f: SessionFile) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Self.color(for: f, now: now))
            if f.event == .needsInput {
                // The waiting rim: fills 2min → 10min, then stops (the escalation has
                // a ceiling; it never keeps growing, speeds up, or goes red).
                //
                // It runs along the tile's OWN edge and STAYS INSIDE THE 24pt
                // FOOTPRINT. Two owner reports came out of getting this wrong: as a
                // 29pt circle in the fill colour it read as "the cube is bigger and
                // rounder than its neighbours", and once given contrast it read as
                // "a weird circle around the cube". Both were the same bug — an
                // indicator drawn outside the thing it describes. A needs_input tile
                // must occupy exactly the same 24pt as every other tile, or the rail
                // stops being a column of equals and starts shouting.
                let wait = waitSeconds(f)
                let progress = queued && wait > 120 ? min((wait - 120) / 480, 1.0) : 0
                if progress > 0 {
                    // Faint full-lap track, so a partly-filled rim reads as progress
                    // rather than as a broken border.
                    RoundedRectangle(cornerRadius: 6)
                        .inset(by: 0.75)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 6)
                        .inset(by: 0.75)
                        .trim(from: 0, to: progress)
                        .stroke(Color.white.opacity(0.85),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
            // IDENTITY STAYS PUT. The centre of the cube always answers "which
            // session is this" at full size — the agent mark, or the user's own icon
            // if they set one. Shrinking Clawd to a 7pt pip and centring a question
            // mark meant the tile changed identity at exactly the moment you looked
            // at it (owner report, 2026-08-19).
            //
            // DESIGN-V2's rule is that colour never carries meaning alone — glyph and
            // hue pair. That rule says a state glyph must be PRESENT, not that it must
            // own the centre, so for needs_input / blocked / failed it becomes a
            // badge in the corner: still a glyph, still paired with the hue, and it
            // keeps its own contrast via a dark backing disc rather than competing
            // with the mark behind it.
            let custom = prefs.icon(for: f)
            let stateBadged = [.needsInput, .blocked, .failed].contains(f.event)
            if let custom {
                customIcon(custom, size: 12)
            } else {
                AgentMarkView(agent: f.agent, size: 13)
            }
            if stateBadged {
                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.55))
                        .frame(width: 12, height: 12)
                    Image(systemName: Self.symbol(for: f, now: now))
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.white)
                }
                .offset(x: -7, y: 7)              // bottom-left badge
            }
            if SessionPresentation.isRecentCompletion(f, now: now) {
                Circle()
                    .fill(Color(red: 0.2, green: 0.85, blue: 0.45))
                    .frame(width: 5, height: 5)
                    .offset(x: 9, y: -9)
            }
        }
        .opacity(f.event == .ended ? 0.5 : (slot.isStaleWorking ? 0.58 : 1.0))
    }

    @ViewBuilder
    private func customIcon(_ icon: Prefs.Icon, size: CGFloat) -> some View {
        if let symbol = icon.symbol, !symbol.isEmpty {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
        } else if let emoji = icon.emoji, !emoji.isEmpty {
            Text(emoji).font(.system(size: size))
        }
    }

    private func waitSeconds(_ f: SessionFile) -> TimeInterval {
        guard let t = ISODate.parse(f.ts) else { return 0 }
        return max(0, now.timeIntervalSince(t))
    }

    static func needsColor(_ f: SessionFile) -> Color {
        f.attention?.kind == .question ? Palette.question : Palette.confirm
    }

    static func color(for f: SessionFile, now: Date = Date()) -> Color {
        switch f.event {
        case .working:    return Palette.working
        case .idle:       return Color.gray.opacity(0.55)
        case .needsInput: return needsColor(f)
        case .blocked:    return Palette.vermillion
        case .done:
            return SessionPresentation.isRecentCompletion(f, now: now)
                ? Color(red: 0.20, green: 0.75, blue: 0.40)
                : Color.gray.opacity(0.55)
        case .failed:     return Palette.vermillion
        case .spawned:    return Color(red: 0.55, green: 0.45, blue: 0.95)
        case .ended:      return Color.gray.opacity(0.40)
        }
    }

    static func symbol(for f: SessionFile, now: Date = Date()) -> String {
        switch f.event {
        case .working:    return "bolt.fill"
        case .idle:       return "moon.zzz.fill"
        case .needsInput: return f.attention?.kind == .question ? "questionmark" : "checkmark.circle.fill"
        case .blocked:    return "hand.raised.fill"
        case .done:
            return SessionPresentation.isRecentCompletion(f, now: now)
                ? "checkmark" : "moon.zzz.fill"
        case .failed:     return "xmark"
        case .spawned:    return "sparkle"
        case .ended:      return "minus"
        }
    }
}
