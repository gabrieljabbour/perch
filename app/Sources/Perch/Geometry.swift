import CoreGraphics

/// The island's layout arithmetic, as a pure value.
///
/// Why this file exists: `app/NOTES.md` → "Geometry invariants" opens with *"three
/// 'root cause' rewrites of island sizing shipped three different bugs… layout
/// can't be verified by reading code."* That is true of the parts that depend on
/// AppKit and SwiftUI — a window's real frame, NSHostingView's coordinate space,
/// when `@Published` fires. It is NOT true of the arithmetic, which is a function
/// of a screen rect and a fleet count and nothing else.
///
/// Keeping the arithmetic here means invariants 1, 3, and 4 can be asserted against
/// *synthetic* screens in the unit suite — headless, in milliseconds, on any
/// machine — instead of only by `tools/perch-check`, which boots the real app and
/// enumerates real displays and therefore cannot run on a locked console or in CI.
///
/// What deliberately stays in `RailWindow`: display selection, the static panel,
/// the `RunLoop.main` hop (invariant 2), and the Cocoa/CoreGraphics y-flip
/// (invariant 5). Those need a real window to be true or false.
enum IslandMetrics {
    static let collapsedWidth: CGFloat = 36
    /// 312 = the approved 252pt unified content column, its 16pt inset, the
    /// 36pt tile strip that stays pinned to the bezel, and an 8pt gutter.
    static let expandedWidth: CGFloat = 312
    static let libraryWidth: CGFloat = 520
    /// See All is explicit navigation rather than a hover expansion, so it can
    /// use more vertical space without making the quiet rail feel intrusive.
    static let libraryHeight: CGFloat = 640

    /// The first-run greeting gets its own envelope, parallel to the library's: an
    /// explicit, pinned surface may be taller than the hover overview, but never
    /// grows past one fixed number either. Owner directive: calm, complete sentences
    /// beat cramped fragments — the envelope is sized to fit the copy, not the other
    /// way around (rendered fit test measures every page).
    static let welcomeHeight: CGFloat = 320
    static let railGutter: CGFloat = 8

    static let padV: CGFloat = 10
    static let padH: CGFloat = 6
    static let eyeH: CGFloat = 14
    static let eyeGap: CGFloat = 8
    static let tileH: CGFloat = 24
    static let tileGap: CGFloat = 6
    /// Overview rows share the exact rail pitch so every centerline matches.
    static let expandedRowH: CGFloat = tileH + tileGap
    /// Expansion always grows downward enough to read as a real surface change.
    static let minGrow: CGFloat = 38
    /// The unified surface is capped so the overview scrolls instead of taking
    /// over the screen.
    static let unifiedCap: CGFloat = 420

    /// Transparent slack around the island inside its panel. ASYMMETRIC, and `top`
    /// is a CONSTANT — both load-bearing. See RailWindow's note: the island is
    /// pinned by its top-right corner and that point must be identical in both
    /// states, so all the give lives on the left and the bottom.
    static let slackLeft: CGFloat = 12
    static let slackTop: CGFloat = 4                     // rounding headroom only
    static func slackBottom(islandHeight: CGFloat) -> CGFloat {
        islandHeight * 0.10 + 8                          // the 1.08 stretch, downward
    }

    /// How far the panel is kept off the bottom of the screen.
    static let bottomMargin: CGFloat = 8
    /// Margin added around the hover trigger for edge wobble.
    static let hoverMargin: CGFloat = 6

    static func collapsedHeight(slotCount n: Int) -> CGFloat {
        padV * 2 + eyeH + eyeGap + CGFloat(n) * tileH + CGFloat(max(n - 1, 0)) * tileGap
    }

    /// Single source of truth for island height — used by BOTH the panel and the
    /// SwiftUI view, so they can never disagree.
    ///
    /// EXPANSION NEVER SHRINKS THE ISLAND. Signal rows are more compact than a tile
    /// per agent, so from 3 agents up the raw expanded height comes out SHORTER
    /// than the collapsed one (5 agents: 186 -> 106). With the top edge pinned
    /// those pixels vanished out from under the very cursor that triggered the
    /// expansion — un-hover, collapse, re-hover, at 4Hz. That was the "it jumps to
    /// the middle of the screen" bug. The floor below is load-bearing.
    static func panelHeight(slotCount n: Int, signalCount: Int, expanded: Bool) -> CGFloat {
        let collapsed = collapsedHeight(slotCount: n)
        if !expanded { return collapsed }
        _ = signalCount // Kept in the API so existing probes retain their schema.
        let unified = min(unifiedCap, 152 + CGFloat(min(n, 6)) * 42)
        return max(unified, collapsed + minGrow)
    }
}

/// One resolved layout: every rect the island needs, for one screen and one fleet.
///
/// Construct it with a screen's *visibleFrame* — ONE coordinate space for both
/// axes. Mixing `visibleFrame` with `frame.maxX` put the island under a right-edge
/// Dock (invariant 5), so this type never sees the full frame at all.
struct IslandLayout: Equatable {
    let visible: CGRect
    let slotCount: Int
    let signalCount: Int
    /// See All swaps in a larger fixed surface than the hover overview.
    let isLibrary: Bool
    let isWelcome: Bool

    init(visible: CGRect, slotCount: Int, signalCount: Int = 0, isLibrary: Bool = false,
         isWelcome: Bool = false) {
        self.visible = visible
        self.slotCount = slotCount
        self.signalCount = signalCount
        self.isLibrary = isLibrary
        self.isWelcome = isWelcome
    }

    var collapsedHeight: CGFloat { IslandMetrics.collapsedHeight(slotCount: slotCount) }

    var expandedHeight: CGFloat {
        // The greeting is an explicit, pinned navigation surface like the library:
        // it owns one taller envelope, and hover can never grow/shrink it mid-read.
        if isWelcome { return IslandMetrics.welcomeHeight }
        return isLibrary
            ? IslandMetrics.libraryHeight
            : IslandMetrics.panelHeight(slotCount: slotCount, signalCount: signalCount,
                                       expanded: true)
    }

    var expandedWidth: CGFloat {
        isLibrary ? IslandMetrics.libraryWidth : IslandMetrics.expandedWidth
    }

    /// The island's top-right corner is the fixed point of the whole layout:
    /// (visible.maxX, anchorTop), identical in both states.
    var anchorTop: CGFloat {
        min(visible.midY + collapsedHeight / 2, visible.maxY - IslandMetrics.slackTop)
    }

    /// Where the island is actually DRAWN, per state. This — not the panel — is
    /// what hover and the eyes key off: the panel carries up to 236pt of
    /// transparent slack, so asserting on it would hide a drifting island.
    func islandRect(expanded: Bool) -> CGRect {
        let w = expanded ? expandedWidth : IslandMetrics.collapsedWidth
        let h = expanded ? expandedHeight : collapsedHeight
        return CGRect(x: visible.maxX - w, y: anchorTop - h, width: w, height: h)
    }

    var collapsedRect: CGRect { islandRect(expanded: false) }
    var expandedRect: CGRect { islandRect(expanded: true) }

    /// THE PANEL NEVER CHANGES SIZE ON HOVER: it is always big enough for the
    /// expanded state, and only the island inside it animates. A resizing panel
    /// moved NSHostingView's coordinate space mid-animation, which read on screen
    /// as the island pulling off the bezel and snapping back.
    var panelFrame: CGRect {
        let expandedH = expandedHeight
        let panelW = IslandMetrics.libraryWidth + IslandMetrics.slackLeft
        let panelH = expandedH + IslandMetrics.slackTop
            + IslandMetrics.slackBottom(islandHeight: expandedH)
        let panelTop = anchorTop + IslandMetrics.slackTop
        let panelY = max(panelTop - panelH, visible.minY + IslandMetrics.bottomMargin)
        return CGRect(x: visible.maxX - panelW, y: panelY,
                      width: panelW, height: panelTop - panelY)
    }

    /// Union of the collapsed island and the island as currently drawn, plus a
    /// margin for edge wobble.
    ///
    /// MONOTONIC BY CONSTRUCTION — the expanded island shares the collapsed one's
    /// top-right corner and is larger in both axes — so hovering can never move
    /// the trigger out from under the cursor. Deriving this from the panel instead
    /// would make the trigger 236pt wider than anything visible; deriving it from
    /// the expanded state alone is the same feedback loop that gave 4Hz flicker.
    func hoverZone(expanded: Bool) -> CGRect {
        islandRect(expanded: expanded)
            .union(collapsedRect)
            .insetBy(dx: -IslandMetrics.hoverMargin, dy: -IslandMetrics.hoverMargin)
    }
}
