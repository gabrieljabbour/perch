import SwiftUI

/// One 24px rail tile. Color + icon carry state; motion is ONE-SHOT only
/// (needs_input pulse, failed flash) and consumed so it never replays.
/// v2: needs split into confirm (amber ✓-circle) vs question (deep-amber ?);
/// blocked/failed are vermillion; a thin arc fills around a QUEUED needs tile
/// from 2min → 10min waited (waiting does the alarming, not the tile).
struct TileView: View {
    let slot: Slot
    let now: Date            // store heartbeat — drives the waiting arc
    let pinned: Bool
    /// This session's terminal is the one the user is looking at right now.
    var focusedTerminal: Bool = false
    /// Which edge the rail is welded to, so the marker can sit on the cube's INBOARD
    /// side. Pinned to the left on every edge, it pointed into the bezel on the left
    /// edge and, on a horizontal strip, sat between two cubes claiming the wrong one.
    var edge: IslandEdge = .right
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
        // "You are here": the terminal tab currently in front is THIS session.
        //
        // A bar hugging the cube's inboard side, deliberately unlike the two markers it
        // must not be confused with — hover strokes the cube's outline, and a pinned
        // session gets a violet frame AROUND it. It is also drawn inside the strip's own
        // padding, so it cannot clip against the silhouette.
        .overlay(alignment: Self.markerAlignment(edge)) {
            if focusedTerminal, slot.file != nil {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white.opacity(0.9))
                    .frame(width: edge.isVertical ? 3 : nil,
                           height: edge.isVertical ? nil : 3)
                    .padding(edge.isVertical ? .vertical : .horizontal, 3)
                    .offset(x: Self.markerOffset(edge).width,
                            y: Self.markerOffset(edge).height)
                    .allowsHitTesting(false)
                    .transition(.opacity)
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
            // NO RING, NO RIM, NO BORDER on a needs_input tile. Owner feedback over
            // three rounds (2026-08-19): as a 29pt circle in the fill colour it read
            // as "the cube is bigger"; given contrast it read as "a weird circle
            // around the cube"; inset to the tile's own edge it read as "a white
            // border around it". A cube that wants you is a cube, the same 24pt as
            // every other cube, and the colour says the rest.
            //
            // The waiting escalation (DESIGN-V2: 2min → 10min, with a ceiling) has no
            // visual representation as a result. If it comes back it should be carried
            // by the tile's OWN fill deepening over time, not by anything drawn around
            // or on top of it.
            // IDENTITY STAYS PUT. The centre always answers "which session is this"
            // at full size — the agent mark, or the user's own icon. Shrinking Clawd
            // to a 7pt pip and centring a question mark changed the tile's identity at
            // exactly the moment you looked at it.
            //
            // needs_input carries NO state glyph: the colour is the signal. That is a
            // deliberate exception to DESIGN-V2's "colour never carries meaning alone",
            // and it costs a colour-blind reader the amber/green distinction — which is
            // why blocked and failed KEEP their corner badge. Those mean something
            // broke, and vermillion on its own does not say so.
            let custom = prefs.icon(for: f)
            let stateBadged = [.needsInput, .blocked, .failed].contains(f.event)
            if let custom {
                customIcon(custom, size: 12)
            } else {
                AgentMarkView(agent: f.agent, size: 13)
            }
            if stateBadged, f.event != .needsInput {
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

    /// The marker hugs the cube on the side facing INTO the screen, so it reads as
    /// belonging to that cube and to no other.
    static func markerAlignment(_ edge: IslandEdge) -> Alignment {
        switch edge {
        case .right: return .leading
        case .left: return .trailing
        case .top: return .bottom
        case .bottom: return .top
        }
    }

    static func markerOffset(_ edge: IslandEdge) -> CGSize {
        switch edge {
        case .right: return CGSize(width: -5, height: 0)
        case .left: return CGSize(width: 5, height: 0)
        case .top: return CGSize(width: 0, height: 5)
        case .bottom: return CGSize(width: 0, height: -5)
        }
    }

    static func needsColor(_ f: SessionFile) -> Color {
        f.attention?.kind == .question ? Palette.question : Palette.confirm
    }

    static func color(for f: SessionFile, now: Date = Date()) -> Color {
        switch f.event {
        case .working:    return Palette.working
        case .idle:       return Palette.calm
        case .needsInput: return needsColor(f)
        case .blocked:    return Palette.vermillion
        case .done:
            return SessionPresentation.isRecentCompletion(f, now: now)
                ? Palette.done
                : Palette.calm
        case .failed:     return Palette.vermillion
        case .spawned:    return Palette.spawned
        case .ended:      return Palette.ended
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
