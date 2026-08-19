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
    @State private var scale: CGFloat = 1.0
    @State private var flash: Double = 0.0

    var body: some View {
        Group {
            if let f = slot.file {
                tile(f)
            } else {
                Color.clear   // ended session: keep the hole, never compact
            }
        }
        .frame(width: 24, height: 24)
        .scaleEffect(scale)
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
        .onChange(of: slot.emphasisNeedsInput, initial: true) { _, isOn in
            guard isOn else { return }
            withAnimation(.easeInOut(duration: 0.15)) { scale = 1.15 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.easeInOut(duration: 0.15)) { scale = 1.0 }
            }
            consumeEmphasis()
        }
        .onChange(of: slot.emphasisFailed, initial: true) { _, isOn in
            guard isOn else { return }
            withAnimation(.easeOut(duration: 0.12)) { flash = 0.55 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                withAnimation(.easeOut(duration: 0.25)) { flash = 0 }
            }
            consumeEmphasis()
        }
    }

    @ViewBuilder
    private func tile(_ f: SessionFile) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Self.color(for: f, now: now))
            if f.event == .needsInput {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Self.needsColor(f), lineWidth: 1.5)
                // Waiting arc: thin ring filling clockwise 2min → 10min (ceiling —
                // waiting escalation tops out, it never keeps growing).
                let wait = waitSeconds(f)
                if queued, wait > 120 {
                    let progress = min((wait - 120) / 480, 1.0)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Self.needsColor(f), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(width: 29, height: 29)
                        .rotationEffect(.degrees(-90))
                }
            }
            // A custom icon replaces the state glyph ONLY for calm states. For
            // needs_input / blocked / failed the state glyph always wins and the
            // custom icon demotes to a corner pip — otherwise DESIGN-V2's rule that
            // "colour never carries meaning alone; glyph + hue pair" breaks at exactly
            // the moment it matters, which is when something needs you.
            let custom = prefs.icon(for: f)
            let stateOwnsGlyph = [.needsInput, .blocked, .failed].contains(f.event)
            if let custom, !stateOwnsGlyph {
                customIcon(custom, size: 12)
            } else if !stateOwnsGlyph {
                AgentMarkView(agent: f.agent, size: 13)
            } else {
                Image(systemName: Self.symbol(for: f, now: now))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            if let custom, stateOwnsGlyph {
                customIcon(custom, size: 8)
                    .offset(x: -8, y: 8)          // bottom-left pip
            } else if stateOwnsGlyph {
                AgentMarkView(agent: f.agent, size: 7)
                    .offset(x: -8, y: 8)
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
