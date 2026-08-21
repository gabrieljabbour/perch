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

    /// FALLBACK ONLY. The greeting's real height is measured from its own rendered
    /// copy at the width the island gives it (`SurfaceMeasure.welcomeIslandHeight`)
    /// and arrives as `IslandLayout.contentHeight`. This constant is what the layout
    /// uses before that measurement exists — never a target to hand-tune.
    ///
    /// History worth keeping: this number was 212 -> 228 -> 320 -> 460 in one
    /// morning because the fit test that was supposed to police it measured the
    /// copy UNWRAPPED (804pt wide, 242pt tall) while the island gives it 258pt
    /// (379pt tall). The gate agreed with every wrong value. Measure at the real
    /// width or do not claim to measure.
    static let welcomeHeight: CGFloat = 460
    /// FALLBACK ONLY, same contract as `welcomeHeight`: a session card's height is
    /// its content's height. It used to be `panelHeight(slotCount:)` — the height
    /// of the OVERVIEW for the current fleet — so a card in a 1-2 cube rail was
    /// given 174-216pt for 222-252pt of content and lost its bottom rows. A card's
    /// size has nothing to do with how many cubes are on the rail.
    static let detailHeight: CGFloat = 300
    /// No surface is allowed to collapse to nothing on a very short screen; below
    /// this it scrolls instead (see `SurfaceScroll`).
    static let minSurfaceHeight: CGFloat = 120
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

    /// The collapsed strip's thickness out from the edge — the same 36pt in every
    /// placement, so a cube is the same size wherever Perch lives.
    static var railThickness: CGFloat { collapsedWidth }

    /// The longest the collapsed cube strip may be on a HORIZONTAL edge.
    ///
    /// A vertical edge can hold ~30 cubes down the side of a laptop screen; the top
    /// edge cannot, and a strip that grew across the whole menu bar would stop
    /// reading as "the notch got bigger" and start reading as a second menu bar.
    /// Cubes past this become a "+N" pip; the expanded overview still lists every
    /// one of them.
    static let maxRailExtentHorizontal: CGFloat = 420

    /// How far the panel is kept off the bottom of the screen.
    static let bottomMargin: CGFloat = 8
    /// Margin added around the hover trigger for edge wobble.
    static let hoverMargin: CGFloat = 6

    /// `showEyes: false` removes the face's row AND its gap, because a rail with an
    /// empty 22pt band at the top reads as a rendering bug rather than as a setting.
    /// The default keeps every existing call site and golden value unchanged.
    /// The face's size ALONG the edge. Sideways it is the eyes' combined width — two
    /// 12pt eyes and the 5pt between them — not their 14pt height. Getting this wrong
    /// by 15pt is not cosmetic: the pill is sized from this number, so the strip's
    /// last cube gets pushed past the silhouette's end and clipped.
    static let faceWidth: CGFloat = 29

    /// Clearance at each END of the strip.
    ///
    /// A horizontal pill needs more than a vertical rail does, and it is not taste:
    /// both ends are rounded by `tipRadius`/`fillet`, and on a horizontal edge the
    /// content runs INTO those curves. At `padV` the strip's extent came out exactly
    /// equal to its content, so the first eye lost its outer pixels to the curve on a
    /// crowded pill. 14 leaves the curve its own space.
    static func railEndPad(horizontal: Bool) -> CGFloat { horizontal ? 14 : padV }

    /// Length of the collapsed strip along its edge.
    static func railExtent(cubeCount n: Int, showEyes: Bool = true,
                           horizontal: Bool = false) -> CGFloat {
        let face = showEyes ? (horizontal ? faceWidth : eyeH) + eyeGap : 0
        return railEndPad(horizontal: horizontal) * 2 + face
            + CGFloat(n) * tileH + CGFloat(max(n - 1, 0)) * tileGap
    }

    static func collapsedHeight(slotCount n: Int, showEyes: Bool = true) -> CGFloat {
        let face = showEyes ? eyeH + eyeGap : 0
        return padV * 2 + face + CGFloat(n) * tileH + CGFloat(max(n - 1, 0)) * tileGap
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
    static func panelHeight(slotCount n: Int, signalCount: Int, expanded: Bool,
                            showEyes: Bool = true) -> CGFloat {
        let collapsed = collapsedHeight(slotCount: n, showEyes: showEyes)
        if !expanded { return collapsed }
        _ = signalCount // Kept in the API so existing probes retain their schema.
        let unified = min(unifiedCap, 152 + CGFloat(min(n, 6)) * 42)
        return max(unified, collapsed + minGrow)
    }
}

/// Which screen edge Perch is welded to.
///
/// The layout was right-edge-and-downward *by construction* until 2026-08-20 —
/// `visible.maxX - w` and `top - h` were written directly into every rect. Making
/// placement a value means the arithmetic is still one pure function of a screen and
/// a fleet, just with one more input, and every edge is asserted by the same
/// headless tests instead of only the one the developer happens to use.
///
/// Two families, not four cases: a VERTICAL edge stacks cubes along y and protrudes
/// along x; a HORIZONTAL edge transposes that. Almost everything below is written in
/// terms of `extent` (along the edge) and `depth` (out from it), because that is the
/// vocabulary in which left and right are the same rule with a mirrored sign.
enum IslandEdge: String, Codable, CaseIterable, Sendable {
    case right, left, top, bottom

    /// Cubes stack along the screen's y axis; the island protrudes along x.
    var isVertical: Bool { self == .right || self == .left }
    var isHorizontal: Bool { !isVertical }

    /// The edge a Dock on this side would occupy. Perch refuses to share an edge
    /// with the Dock — two things fighting for the same strip of screen is a worse
    /// outcome than not offering the placement.
    var dockOrientation: String {
        switch self {
        case .right: return "right"
        case .left: return "left"
        case .top: return "top"        // macOS has no top Dock; kept for totality
        case .bottom: return "bottom"
        }
    }

    var label: String {
        switch self {
        case .right: return "Right"
        case .left: return "Left"
        case .top: return "Top"
        case .bottom: return "Bottom"
        }
    }
}

/// Which surface the island is showing, and — the part that matters for sizing —
/// whether the user got there by MOVING THE CURSOR or by CLICKING.
///
/// That distinction is the whole reason sizing rules differ. Hover-owned height
/// must depend only on the fleet: anything else (content, selection, the cursor)
/// closes a feedback loop where expanding changes the trigger that caused the
/// expansion, which is the 4Hz flicker in `panelHeight`'s note. A surface the user
/// explicitly opened has no such loop — the cursor is not holding it open — so it
/// may be sized by its own content and may use the screen above the anchor.
enum IslandSurface: Equatable, Sendable {
    /// Hover (transient) or its pinned twin: the aligned roster.
    case overview
    /// A pinned session card, including rename.
    case detail
    /// See all sessions.
    case library
    /// The first-run greeting.
    case welcome
    /// Preferences.
    case settings

    /// True when the user clicked to get here, so content may drive the height.
    var isExplicit: Bool { self != .overview }
}

/// One resolved layout: every rect the island needs, for one screen and one fleet.
///
/// Construct it with a screen's *visibleFrame* — ONE coordinate space for both
/// axes. Mixing `visibleFrame` with `frame.maxX` put the island under a right-edge
/// Dock (invariant 5), so this type never sees the full frame at all.
struct IslandLayout: Equatable {
    let visible: CGRect
    /// Which screen edge Perch is welded to. Defaults to `.right`, which is what
    /// every pre-placement call site and every golden value assumes.
    let edge: IslandEdge
    /// The display's FULL frame, including the menu bar row that `visibleFrame`
    /// excludes. Only the top placement uses it, and it is what lets the island reach
    /// the physical top of the screen instead of starting 32pt below it. Defaults to
    /// `visible`, which is exactly the old behaviour for every other edge.
    let full: CGRect
    /// The built-in display's notch, in screen coordinates, when the island is on the
    /// top edge of a display that has one. The top placement is supposed to read as
    /// the notch itself growing, so the collapsed pill is never narrower than the
    /// notch and is centred on it rather than on the screen.
    let notch: CGRect?
    let slotCount: Int
    let signalCount: Int
    let surface: IslandSurface
    /// The face occupies a row of the collapsed rail, so switching it off is a
    /// geometry change, not just a hidden view.
    let showEyes: Bool
    /// What the surface's content actually needs, in ISLAND height (content plus
    /// `padV` top and bottom), measured by `SurfaceMeasure` at the width the island
    /// really gives it. nil = not measured; the fallback constants are used.
    ///
    /// This is the one input that lets a card or the greeting be the size of its
    /// own copy instead of a hand-tuned constant. It is only ever consulted for
    /// explicit surfaces, so invariant 4 still holds where it was written to hold.
    let contentHeight: CGFloat?

    init(visible: CGRect, slotCount: Int, signalCount: Int = 0,
         surface: IslandSurface = .overview, contentHeight: CGFloat? = nil,
         showEyes: Bool = true, edge: IslandEdge = .right, notch: CGRect? = nil,
         full: CGRect? = nil) {
        self.visible = visible
        self.full = full ?? visible
        self.edge = edge
        self.notch = notch
        self.slotCount = slotCount
        self.signalCount = signalCount
        self.surface = surface
        self.contentHeight = contentHeight
        self.showEyes = showEyes
    }

    /// How much of the island's depth is the NOTCH's own band — the strip of screen
    /// the physical cutout occupies, where nothing can be drawn.
    ///
    /// The top placement is supposed to BE the notch, not sit under it. So the
    /// silhouette starts at the true top of the display (`full.maxY`) and the first
    /// `notchInset` points of it are deliberately hidden behind the cutout: black
    /// against black, the pill reads as the notch growing downward. Cubes are pushed
    /// past that band, because a cube drawn inside it would simply not exist.
    ///
    /// Zero on every other edge, and on a display with no notch — there the top
    /// placement is an ordinary pill welded over the menu bar row.
    var notchInset: CGFloat {
        guard edge == .top, let notch else { return 0 }
        return notch.height
    }

    /// The line the island is welded to, along the depth axis.
    var weldLine: CGFloat {
        switch edge {
        case .top: return full.maxY          // the physical top, menu bar row included
        case .bottom: return visible.minY
        case .right: return visible.maxX
        case .left: return visible.minX
        }
    }

    var isLibrary: Bool { surface == .library }
    var isWelcome: Bool { surface == .welcome }

    /// Kept as `collapsedHeight` because the probes, the checker and the golden
    /// values all speak it: on a vertical edge it IS the island's height. On a
    /// horizontal edge the same number is its width. That is the transposition —
    /// `collapsedExtent` is the honest name and this is its alias.
    var collapsedHeight: CGFloat { collapsedExtent }

    /// Length of the collapsed strip ALONG the edge.
    ///
    /// The "+N" pip occupies a cube's slot in the DRAWN strip, so it has to occupy one
    /// here too. Measuring only the cubes left the strip exactly one pitch longer than
    /// the silhouette sized from this number, and SwiftUI paid for the difference by
    /// squeezing the face — half the first eye disappeared off the end of a crowded
    /// pill. `visibleCubeCount` already holds a slot back for the pip, so this can
    /// never exceed `maxCollapsedExtent`.
    var collapsedExtent: CGFloat {
        let drawn = visibleCubeCount + (hasCubeOverflow ? 1 : 0)
        let strip = IslandMetrics.railExtent(cubeCount: drawn, showEyes: showEyes,
                                            horizontal: edge.isHorizontal)
        // A pill NARROWER than the notch cannot read as the notch: you would see the
        // cutout's shoulders sticking out either side of it.
        guard edge == .top, let notch else { return strip }
        return max(strip, notch.width)
    }

    /// How much room the strip has along this edge before it would leave the screen.
    var maxCollapsedExtent: CGFloat {
        switch edge {
        case .right, .left:
            // The full height, less the margins the panel keeps at both ends. This
            // also retires the old "collapsed rail clips past ~35 cubes" bug: it now
            // overflows into a pip instead of off the screen.
            return max(visible.height - IslandMetrics.slackTop - IslandMetrics.bottomMargin,
                       IslandMetrics.railExtent(cubeCount: 0, showEyes: showEyes))
        case .top, .bottom:
            return min(IslandMetrics.maxRailExtentHorizontal,
                       visible.width - IslandMetrics.hoverMargin * 2)
        }
    }

    /// How many cubes the collapsed strip actually shows. The rest become a "+N" pip;
    /// nothing is ever silently dropped, and the expanded overview lists all of them.
    var visibleCubeCount: Int {
        guard slotCount > 0 else { return 0 }
        let overhead = IslandMetrics.railExtent(cubeCount: 0, showEyes: showEyes,
                                               horizontal: edge.isHorizontal)
        let pitch = IslandMetrics.tileH + IslandMetrics.tileGap
        // The pip occupies one pitch of its own once it exists, so solve for the
        // count that leaves room for it rather than for one more cube.
        let roomForCubes = maxCollapsedExtent - overhead + IslandMetrics.tileGap
        let fits = max(Int((roomForCubes / pitch).rounded(.down)), 1)
        if fits >= slotCount { return slotCount }
        return max(fits - 1, 1)                 // one slot back for the pip
    }

    var hiddenCubeCount: Int { max(slotCount - visibleCubeCount, 0) }
    var hasCubeOverflow: Bool { hiddenCubeCount > 0 }

    /// What the surface would like if the screen were infinite. Screen-independent
    /// on purpose: `expandedHeight` is the only place the display gets a vote, so
    /// "what the content needs" and "what fits" never get tangled together.
    var preferredHeight: CGFloat {
        switch surface {
        case .overview:
            // Unchanged: fleet count only. Hover owns this surface (invariant 4).
            return IslandMetrics.panelHeight(slotCount: slotCount,
                                             signalCount: signalCount, expanded: true,
                                             showEyes: showEyes)
        case .detail:
            return max(contentHeight ?? IslandMetrics.detailHeight,
                       IslandMetrics.minSurfaceHeight)
        case .welcome, .settings:
            return max(contentHeight ?? IslandMetrics.welcomeHeight,
                       IslandMetrics.minSurfaceHeight)
        case .library:
            // The library's list is unbounded and already scrolls, so its own
            // content height is not a useful target — it asks for the approved
            // browsing height and takes less only when the screen is short.
            return min(contentHeight ?? IslandMetrics.libraryHeight,
                       IslandMetrics.libraryHeight)
        }
    }

    // MARK: - Extent axis (along the edge)

    /// The fixed point of the layout, along the edge.
    ///
    /// VERTICAL edges pin the island's leading (top) end, so growth is downward only
    /// and the corner the cursor is sitting next to never moves. HORIZONTAL edges pin
    /// the CENTRE instead and grow symmetrically, because the top placement is meant
    /// to read as the notch widening — and a notch that grows out of one end reads as
    /// a bar sliding, not as a notch.
    var anchorTop: CGFloat {
        min(visible.midY + collapsedExtent / 2, visible.maxY - IslandMetrics.slackTop)
    }

    /// Centre of the strip along a horizontal edge: the notch's centre when merging
    /// with one, otherwise the middle of the screen.
    var anchorCenterX: CGFloat {
        let center = notch.map(\.midX) ?? visible.midX
        let half = max(collapsedExtent, expandedExtent) / 2
        // Never let a wide surface push the island off either end of the screen.
        return min(max(center, visible.minX + half), visible.maxX - half)
    }

    /// Room from the collapsed anchor down to the bottom of the visible frame.
    /// This — not the screen height — is what a downward-only surface can use, and
    /// it is roughly HALF the screen, because `anchorTop` centres the collapsed
    /// rail. That is why 640pt of See All never fit on a laptop.
    var roomBelowAnchor: CGFloat {
        anchorTop - visible.minY - IslandMetrics.bottomMargin
    }

    /// The island's leading edge along the extent axis, for the surface being shown.
    ///
    /// The collapsed anchor is the fixed point for HOVER: the overview grows away
    /// from the edge only, so expanding can never move the surface out from under the
    /// cursor that is holding it open. An explicit surface is opened by a click, so
    /// when it does not fit it RISES instead of truncating — bounded by the top of the
    /// visible frame. `hoverZone` still unions the collapsed rect, so the trigger
    /// stays monotonic either way. Horizontal edges have no such problem: their
    /// surface grows along DEPTH, where the whole screen is available.
    var surfaceTop: CGFloat {
        guard edge.isVertical, surface.isExplicit else { return anchorTop }
        let overflow = preferredHeight - roomBelowAnchor
        guard overflow > 0 else { return anchorTop }
        return min(anchorTop + overflow, visible.maxY - IslandMetrics.slackTop)
    }

    /// The tallest island this screen can show for this surface without any part of
    /// it hanging off the visible frame. Every surface scrolls, so hitting this cap
    /// costs the user a scroll — never a missing button.
    var maxSurfaceHeight: CGFloat {
        switch edge {
        case .right, .left:
            return max(surfaceTop - visible.minY - IslandMetrics.bottomMargin,
                       IslandMetrics.minSurfaceHeight)
        case .top, .bottom:
            // Depth, not extent: the surface hangs off the strip into the full height
            // of the screen, so it is limited by the display, not by the anchor.
            return max(weldLineToFarSide - notchInset - IslandMetrics.railThickness
                        - IslandMetrics.bottomMargin,
                       IslandMetrics.minSurfaceHeight)
        }
    }

    /// Room from the weld line to the opposite side of the usable screen.
    var weldLineToFarSide: CGFloat {
        switch edge {
        case .top: return full.maxY - visible.minY
        case .bottom: return visible.maxY - visible.minY
        case .right: return visible.maxX - visible.minX
        case .left: return visible.maxX - visible.minX
        }
    }

    var expandedHeight: CGFloat { min(preferredHeight, maxSurfaceHeight) }

    /// True when the screen, not the content, decided the height — i.e. the surface
    /// is showing less than it wanted and the user will have to scroll.
    var isHeightLimitedByScreen: Bool { preferredHeight > maxSurfaceHeight }

    var expandedWidth: CGFloat {
        isLibrary ? IslandMetrics.libraryWidth : IslandMetrics.expandedWidth
    }

    // MARK: - The island's rects, per edge

    /// Length along the edge when expanded. A vertical edge grows along the extent
    /// axis (the surface's height); a horizontal one keeps the surface's WIDTH, but
    /// never less than the strip it has to contain.
    var expandedExtent: CGFloat {
        switch edge {
        case .right, .left:
            return expandedHeight
        case .top, .bottom:
            return min(max(expandedWidth, collapsedExtent),
                       visible.width - IslandMetrics.hoverMargin * 2)
        }
    }

    /// Distance the island protrudes from its edge when expanded. On a horizontal
    /// edge that is the strip plus the surface hanging below it — the dynamic-island
    /// shape: cubes on the edge, content underneath.
    var expandedDepth: CGFloat {
        switch edge {
        case .right, .left:
            return expandedWidth
        case .top, .bottom:
            return notchInset + IslandMetrics.railThickness + expandedHeight
        }
    }

    /// Where the island is actually DRAWN, per state. This — not the panel — is
    /// what hover and the eyes key off: the panel carries transparent slack, so
    /// asserting on it would hide a drifting island.
    func islandRect(expanded: Bool) -> CGRect {
        let depth = expanded ? expandedDepth : notchInset + IslandMetrics.railThickness
        let extent = expanded ? expandedExtent : collapsedExtent
        switch edge {
        case .right:
            let top = expanded ? surfaceTop : anchorTop
            return CGRect(x: weldLine - depth, y: top - extent,
                          width: depth, height: extent)
        case .left:
            let top = expanded ? surfaceTop : anchorTop
            return CGRect(x: weldLine, y: top - extent,
                          width: depth, height: extent)
        case .top:
            return CGRect(x: anchorCenterX - extent / 2, y: weldLine - depth,
                          width: extent, height: depth)
        case .bottom:
            return CGRect(x: anchorCenterX - extent / 2, y: weldLine,
                          width: extent, height: depth)
        }
    }

    var collapsedRect: CGRect { islandRect(expanded: false) }
    var expandedRect: CGRect { islandRect(expanded: true) }

    /// THE PANEL NEVER CHANGES SIZE ON HOVER: it is always big enough for the
    /// expanded state, and only the island inside it animates. A resizing panel moved
    /// NSHostingView's coordinate space mid-animation, which read on screen as the
    /// island pulling off the bezel and snapping back.
    ///
    /// The island is already capped at `maxSurfaceHeight`, so it sits fully inside
    /// the visible frame and only the transparent stretch slack can be cut off on a
    /// short screen. Before, the island was uncapped and the PANEL was clamped, which
    /// is backwards — the window then cropped real content.
    var panelFrame: CGRect {
        let expandedH = expandedHeight
        let slackAlongDepth = IslandMetrics.slackLeft
        let slackAhead = IslandMetrics.slackTop
        let slackBehind = IslandMetrics.slackBottom(islandHeight: expandedH)
        switch edge {
        case .right, .left:
            let panelW = IslandMetrics.libraryWidth + slackAlongDepth
            let panelH = expandedH + slackAhead + slackBehind
            let panelTop = surfaceTop + slackAhead
            let panelY = max(panelTop - panelH, visible.minY)
            let x = edge == .right ? visible.maxX - panelW : visible.minX
            return CGRect(x: x, y: panelY, width: panelW, height: panelTop - panelY)
        case .top, .bottom:
            // Extent gets slack at BOTH ends here, because a horizontal island grows
            // symmetrically from its centre.
            let island = expandedRect
            let panelW = min(island.width + slackAlongDepth * 2, visible.width)
            // The span the panel may occupy is measured from ITS OWN weld line, and the
            // top edge's weld line is the display's physical top — above `visible`.
            // Clamping to `visible.height` made the panel up to 25pt shorter than the
            // island it contains (a 40-cube fleet or a tall card on the top edge), so
            // the window clipped the bottom of its own content. Found by a sweep over
            // every edge x surface x fleet combination, not by a scenario.
            let span = edge == .top ? full.maxY - visible.minY : visible.height
            let panelH = min(island.height + slackAhead + slackBehind, span)
            let x = min(max(island.midX - panelW / 2, visible.minX), visible.maxX - panelW)
            let y = edge == .top ? full.maxY - panelH : visible.minY
            return CGRect(x: x, y: y, width: panelW, height: panelH)
        }
    }

    /// Union of the collapsed island and the island as currently drawn, plus a
    /// margin for edge wobble.
    ///
    /// MONOTONIC BY CONSTRUCTION — the expanded island contains the collapsed one on
    /// every edge (vertical edges share a pinned corner and grow; horizontal edges
    /// share a centre and grow both ways) — so hovering can never move the trigger
    /// out from under the cursor. Deriving it from the panel instead would make the
    /// trigger wider than anything visible; deriving it from the expanded state alone
    /// is the same feedback loop that gave the 4Hz flicker.
    func hoverZone(expanded: Bool) -> CGRect {
        islandRect(expanded: expanded)
            .union(collapsedRect)
            .insetBy(dx: -IslandMetrics.hoverMargin, dy: -IslandMetrics.hoverMargin)
    }
}
