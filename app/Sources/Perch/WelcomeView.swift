import SwiftUI

/// Every word the greeting is allowed to say, in one place.
///
/// Two hard constraints shape this copy: the entire greeting must fit the
/// empty-fleet island (152pt of height, a 252pt column — no scrolling, ever),
/// and every string must stay short enough to sit on one line at the 9.5pt
/// body size that budget requires. OnboardingPrefsTests asserts both.
enum WelcomeCopy {
    static let title1 = "Hi — I'm Perch."
    static let sub1 = "I keep an eye on your AI coding sessions. Each coloured cube on this edge is one conversation — you never have to hunt through terminal windows again."
    /// The tile colour legend, teaching the palette the rail actually uses.
    static let legend1: [(Color, String)] = [
        (Palette.working, "Blue — it's working on something right now."),
        (Palette.confirm, "Amber — it's waiting for you to answer."),
        (Palette.vermillion, "Red — it's stuck or something failed. Green — just finished, all good."),
        (Color.gray.opacity(0.55), "Gray — open and calm. A faded cube is an ended one."),
    ]
    static let arrival1 = "Open a session in Claude Code, Codex or Amplifier — its cube shows up here within seconds."

    static let title2 = "How to look around"
    static let bullets2 = [
        "Hover anywhere on this edge to see what every session is doing at a glance.",
        "Click a cube for its card — its status, what it's up to, and Open session to jump straight back to that terminal.",
        "Right-click a cube or the rail for pinning, icons, tidying, and this tour.",
        "See all sessions keeps your full history, searchable, so you can resume closed conversations.",
    ]
    static let ethos2 = "I never interrupt. Amber simply waits until you look — no sounds, no badges, no hurry."

    static let gotIt = "Got it"
    static let next = "Next"
}

/// The one-shot first-run greeting, rendered INSIDE the existing expanded
/// overview envelope (state `.welcome`). No window, no overlay, no sizing
/// math of its own: it lives in the 252pt content column and the standard
/// expand/collapse spring carries it in and out.
///
/// The fit budget is the spec's hard rule: at an empty fleet the island offers
/// 152pt minus 20pt of vertical padding = 132pt. Title + pages + button below
/// total ~131pt, reached by the spec's own rule order — copy shrunk to
/// one-liners first, body at the 9.5pt floor second. The island is never
/// grown and there is never a ScrollView here.
struct WelcomeView: View {
    let onDismiss: () -> Void

    @State private var page = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if page == 0 {
                pageOne
                    .transition(.identity)   // instant swap: no motion of our own
            } else {
                pageTwo
                    .transition(.identity)
            }
            Spacer(minLength: 0)
            Button(page == 0 ? WelcomeCopy.next : WelcomeCopy.gotIt) {
                if page == 0 {
                    page = 1                  // plain state flip, unanimated
                } else {
                    onDismiss()
                }
            }
            .buttonStyle(UnifiedPrimaryButtonStyle())
            .padding(.top, 1)
        }
        .frame(width: 252, alignment: .topLeading)
    }

    /// Page dots + the close button. The header row is the only 12pt of
    /// overhead the greeting spends beyond its copy.
    private var header: some View {
        HStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(i == page ? 0.85 : 0.25))
                    .frame(width: 4, height: 4)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(width: 12, height: 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close the introduction")
        }
        .frame(height: 12)
    }

    private var pageOne: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(WelcomeCopy.title1)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .padding(.top, 2)
            Text(WelcomeCopy.sub1)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.white.opacity(0.72))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(WelcomeCopy.legend1.indices, id: \.self) { i in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(WelcomeCopy.legend1[i].0)
                            .frame(width: 8, height: 8)
                        Text(WelcomeCopy.legend1[i].1)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.top, 2)
            Text(WelcomeCopy.arrival1)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.white.opacity(0.72))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    private var pageTwo: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(WelcomeCopy.title2)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(WelcomeCopy.bullets2.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Circle()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 2 }
                        Text(WelcomeCopy.bullets2[i])
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 2)
            Text(WelcomeCopy.ethos2)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.white.opacity(0.55))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }
}
