import SwiftUI

/// The first-run greeting. An explicit, pinned surface (state `.welcome`) that owns
/// its own envelope (`IslandMetrics.welcomeHeight`) rather than trying to teach in
/// the empty-fleet hover budget — that constraint once squeezed the copy into
/// fragments, and the owner's directive is that real sentences come first.
///
/// Three pages, plain type, no truncation. What changes when copy grows is the
/// envelope: a rendered-fit test asserts the pages stay inside it, and the envelope
/// constant is measured, never eyeballed.
struct WelcomeView: View {
    let onDismiss: () -> Void
    @State private var page: Int

    init(onDismiss: @escaping () -> Void, startPage: Int = 0) {
        self.onDismiss = onDismiss
        _page = State(initialValue: startPage)
    }

    private let bodyFont: CGFloat = 12.5
    private let bodyColor = Color.white.opacity(0.78)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Group {
                if page == 0 { pageOne } else if page == 1 { pageTwo } else { pageThree }
            }
            .transition(.identity)          // instant swap: no motion of our own
            Spacer(minLength: 0)
            Button(page < WelcomeCopy.pageCount - 1 ? WelcomeCopy.next : WelcomeCopy.gotIt) {
                if page < WelcomeCopy.pageCount - 1 {
                    page += 1                  // plain state flip, unanimated
                } else {
                    onDismiss()
                }
            }
            .buttonStyle(UnifiedPrimaryButtonStyle())
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        // The island's silhouette ends in a rounded tip; nothing may ride the
        // wall. This is what kept clipping the Done button at the bottom edge.
        .padding(.top, 6)
        .padding(.bottom, 26)
    }

    /// Page dots + the close button.
    private var header: some View {
        HStack(spacing: 5) {
            ForEach(0..<WelcomeCopy.pageCount, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(i == page ? 0.85 : 0.25))
                    .frame(width: 5, height: 5)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close the introduction")
        }
        .frame(height: 14)
    }

    private var pageOne: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(WelcomeCopy.title1)
            body(WelcomeCopy.sub1)
            // The legend's dot IS the colour it describes, in the exact palette the
            // cube is painted with (Palette.legend, shared with TileView). A neutral
            // dot made the reader match a colour word to a colour they had to
            // remember; the swatch makes the sentence self-evidently about the thing
            // sitting on their bezel.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(WelcomeCopy.legend, id: \.text) { entry in
                    BodyText(entry.text, dot: Palette.legend(for: entry.state))
                }
            }
            .padding(.top, 1)
            body(WelcomeCopy.arrival1)
        }
        .accessibilityElement(children: .combine)
    }

    private var pageTwo: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(WelcomeCopy.title2)
            ForEach(WelcomeCopy.verbs.indices, id: \.self) { i in
                bullet(WelcomeCopy.verbs[i])
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var pageThree: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(WelcomeCopy.title3)
            ForEach(WelcomeCopy.tidying.indices, id: \.self) { i in
                bullet(WelcomeCopy.tidying[i])
            }
            body(WelcomeCopy.ethos2)
                .foregroundStyle(bodyColor.opacity(0.85))
                .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.92))
    }

    private func body(_ text: String) -> Text {
        Text(text)
            .font(.system(size: bodyFont))
    }

    /// A legend line: a colour swatch and the sentence it explains. `dot` defaults
    /// to the neutral bullet used everywhere else on this surface.
    private func BodyText(_ text: String, dot: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle()
                .fill(dot ?? bodyColor.opacity(0.4))
                // A swatch has to be big enough to read AS a colour; the neutral
                // bullet stays 5pt so the other pages are untouched.
                .frame(width: dot == nil ? 5 : 7, height: dot == nil ? 5 : 7)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3 }
            body(text)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle()
                .fill(bodyColor.opacity(0.4))
                .frame(width: 5, height: 5)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3 }
            body(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// All greeting copy in one place; any derived length caps/tests live next to it.
/// Every string: a complete sentence in plain English, and never truncated by the
/// view (no line limits on this surface).
enum WelcomeCopy {
    static let pageCount = 3

    // Page 1 — what Perch is.
    static let title1 = "Hi — I'm Perch."
    static let sub1 = "I watch all your AI coding sessions and keep them here as colored cubes, on the right edge of your screen — one cube per conversation."
    static let line1 = "Blue means it's working right now."
    static let line2 = "Amber means it's waiting for you to answer."
    static let line3 = "Red means it's stuck, or something failed."
    static let line4 = "Green means finished within the hour."
    static let line5 = "Gray means open and calm; faded gray means ended."

    /// Each legend line paired with the state whose colour it describes, so the
    /// swatch beside it is painted by `Palette.legend` rather than by a literal
    /// colour typed into the view.
    struct LegendEntry {
        let state: SessionDisplayState
        let text: String
    }

    static let legend: [LegendEntry] = [
        .init(state: .working(stale: false), text: line1),
        .init(state: .needsApproval, text: line2),
        .init(state: .failed, text: line3),
        .init(state: .done, text: line4),
        .init(state: .ready, text: line5),
    ]
    static let arrival1 = "Open a session in Claude Code, Codex, or Amplifier — its cube shows up here within seconds."
    static let bullet1 = "Click a cube or row for its card: what it's doing, its folder, and Open session to jump back to that exact terminal."
    static let bullet2 = "Pin keeps a cube at the top of the rail, framed in violet — no matter how old it gets. Click the card's pin again to unpin."
    static let bullet3 = "Rename a session from its card to replace my guessed title with your own."
    static let bullet4 = "Right-click any cube for icons, pinning, and everything else; right-click the rail itself for rail-level options."

    // Page 2 — the verbs.
    static let title2 = "How to use the rail"
    static let verbs = [
        "Hover this edge to see every session at a glance, one aligned line per cube.",
        "Click a cube for its card: its status, what it's up to, and Open session — the fast way back to that exact terminal window.",
        "Right-click the rail (any non-cube area) for icons, pinning, this tour again, and tidying.",
        "Pin a cube and it stays at the top of the rail, framed in violet, no matter how old the session gets.",
        "See all sessions holds your full searchable history — resumable even after a day's gone by.",
    ]

    // Page 3 — tidying + the ethos.
    static let title3 = "Keep it tidy, forget it exists"
    static let tidying = [
        "Remove from rail clears a calm cube without closing anything; it remains in See all sessions.",
        "Change your mind? Same menu has Restore hidden sessions to bring them all back.",
        "If a cube is a regular companion, give it an icon from the right-click menu.",
        "Rename from the card to put your name on a session — mine are only guesses.",
        "Right-click the rail itself for this tour again, any time (\"How Perch works\").",
    ]
    static let ethos2 = "I never interrupt. An amber cube simply waits until you look — no sounds, no badges, no hurry."

    static let gotIt = "Got it"
    static let next = "Next"
}
