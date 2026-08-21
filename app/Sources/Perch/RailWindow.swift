import AppKit
import SwiftUI
import Combine

// MARK: - Eyes (the bird)

/// Eyes are a pure function of agent state: blink (2.6-6.5s random), idle
/// saccades (never +x - the bird never glances into the wallpaper), pupils
/// track the cursor within ~400px, dilate +25% while anything is queued,
/// sleep after 5min all-quiet, wake instantly on any state change.
@MainActor
final class EyeModel: ObservableObject {
    @Published var lidScale: CGFloat = 1.0        // 1 = open, ~0.08 = closed
    @Published var pupilOffset: CGSize = .zero    // view coords (+y down), clamped ±2.2
    @Published var dilated = false                // pupils +25% while anything needs you
    @Published var asleep = false                 // 5 min all-quiet
    @Published var happy = false                  // closed-arc celebration, ~900ms

    var islandCenterProvider: (() -> CGPoint)?    // screen coords (AppKit origin)
    var allQuietProvider: (() -> Bool)?           // no working/blocked/needs_input anywhere

    private var blinkTask: Task<Void, Never>?
    private var saccadeTask: Task<Void, Never>?
    private var cursorTimer: Timer?
    private var quietSince = Date()
    private var cursorNear = false

    func start() {
        guard blinkTask == nil else { return }
        blinkTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 2.6...6.5) * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.blinkOnce()
            }
        }
        saccadeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Double.random(in: 0.35...0.70) * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.saccade()
            }
        }
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pollCursor() }
        }
    }

    /// Give the face back its cost when the user turns it off. Hiding the view would
    /// leave three timers running — blink, saccade, and a 15Hz cursor poll that
    /// publishes pupil offsets nothing draws.
    func stop() {
        blinkTask?.cancel(); blinkTask = nil
        saccadeTask?.cancel(); saccadeTask = nil
        cursorTimer?.invalidate(); cursorTimer = nil
        pupilOffset = .zero
        lidScale = 1
        happy = false
    }

    /// Any real state change wakes the bird instantly and resets the sleep clock.
    func poke() {
        quietSince = Date()
        if asleep {
            asleep = false
            withAnimation(.easeOut(duration: 0.12)) { lidScale = 1 }
        }
    }

    /// One-shot happy arcs on queue clear. Caller gates PERCH_FESTIVITY.
    func celebrate() {
        happy = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            self?.happy = false
        }
    }

    private func blinkOnce() {
        guard !asleep, !happy else { return }
        withAnimation(.easeInOut(duration: 0.08)) { lidScale = 0.08 }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard let self, !self.asleep, !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.08)) { self.lidScale = 1 }
        }
    }

    private func saccade() {
        guard !asleep, !happy, !cursorNear else { return }
        pupilOffset = CGSize(
            width: -CGFloat.random(in: 0.4...2.2),   // never toward the wallpaper
            height: CGFloat.random(in: -2.0...2.0)
        )
    }

    private func pollCursor() {
        // Cheap early exit BEFORE any work: with the display asleep there is no cursor
        // to track and no pupil anyone could see. RailWindow stops this timer on
        // screensDidSleep, but a sleep that races the timer would otherwise still pay
        // for a frame's worth of work.
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return }
        if allQuietProvider?() == true {
            if Date().timeIntervalSince(quietSince) > 300, !asleep {
                asleep = true
                withAnimation(.easeInOut(duration: 0.25)) { lidScale = 0.08 }
            }
        } else {
            poke()
        }
        guard !asleep else { return }
        let loc = NSEvent.mouseLocation
        guard let c = islandCenterProvider?() else { cursorNear = false; return }
        let dx = loc.x - c.x
        let dy = -(loc.y - c.y)                      // AppKit y-up -> view y-down
        cursorNear = (dx * dx + dy * dy) < 400 * 400
        if cursorNear {
            let m: CGFloat = 2.2
            pupilOffset = CGSize(
                width: min(m, max(-m, dx / 40)),
                height: min(m, max(-m, dy / 40))
            )
        }
    }
}

// MARK: - Eye views

/// Smile arc for happy (queue-clear) eyes.
private struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.7)
        )
        return p
    }
}

struct EyesView: View {
    @ObservedObject var eyes: EyeModel

    /// One instance, one position, in both island states — see RailView.strip.
    var body: some View {
        HStack(spacing: 5) {
            eye
            eye
        }
        .frame(maxWidth: .infinity)
        .frame(height: RailWindow.eyeH)
    }

    private var eye: some View {
        ZStack {
            if eyes.happy {
                SmileArc()
                    .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 9, height: 4.5)
            } else if eyes.asleep {
                RoundedRectangle(cornerRadius: 0.7)
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 9, height: 1.4)
            } else {
                Circle()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: 8, height: 8)
                Circle()
                    .fill(Color(white: 0.08))
                    .frame(width: 3.4, height: 3.4)
                    .scaleEffect(eyes.dilated ? 1.25 : 1.0)
                    .offset(x: eyes.pupilOffset.width, y: eyes.pupilOffset.height)
            }
        }
        .frame(width: 12, height: 12)
        .scaleEffect(y: (eyes.happy || eyes.asleep) ? 1 : eyes.lidScale)
    }
}

// MARK: - Rail view (collapsed tiles <-> expanded hover state)

/// The resolved island size, published by `relayout()` and read by `RailView`.
///
/// ONE NUMBER, ONE OWNER. The view used to recompute island height itself from the
/// same constants the panel used — which worked only as long as height was a pure
/// function of the fleet. Now that an explicit surface is sized by its measured
/// content and clamped by the display, "the same formula in two places" would mean
/// two answers: a card laid out at 300pt inside a window sized for 222pt. The panel
/// resolves the layout; the view is told the result.
@MainActor
final class IslandGeometryModel: ObservableObject {
    /// The whole resolved layout, not a handful of extracted numbers.
    ///
    /// Placement made the extracted-numbers version untenable: with four edges the
    /// view needs the island's width AND height AND which way it grows AND how many
    /// cubes fit, and every one of those recomputed in the view is another chance for
    /// the window and its content to disagree. `IslandLayout` is a pure Equatable
    /// value, so publishing it whole is cheap and there is exactly one answer.
    @Published var layout: IslandLayout?

    var edge: IslandEdge { layout?.edge ?? .right }
    /// Island height for the CURRENT surface, already clamped to the screen.
    var expandedHeight: CGFloat { layout?.expandedHeight ?? IslandMetrics.detailHeight }
    /// True when the screen forced the surface shorter than its content wants, so
    /// the surface should show its scroll affordance.
    var scrolls: Bool { layout?.isHeightLimitedByScreen ?? false }
}

struct RailView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var history: SessionHistoryStore
    // Eyes publish at 15Hz while following the cursor. EyesView observes that
    // model directly; a plain reference here keeps pupil movement from
    // invalidating the overview/library and interrupting scroll momentum.
    let eyes: EyeModel
    @ObservedObject var interaction: PerchInteractionCoordinator
    @ObservedObject var geometry: IslandGeometryModel
    let onOpen: (Slot) -> Void
    let onResume: (HistoricalSession) -> Void

    @ObservedObject private var prefs = Prefs.shared
    @State private var stretchY: CGFloat = 1.0
    @State private var overviewLens: SessionStatusLens = .all

    private var festivity: Bool {
        ProcessInfo.processInfo.environment["PERCH_FESTIVITY"] != "off"
    }

    var body: some View {
        let expanded = interaction.state != .collapsed
        let edge = geometry.edge
        // The island's SIZE comes from the panel's resolved layout, whole — see
        // IslandGeometryModel. With four placements the view can no longer derive it
        // without repeating the edge arithmetic, and a repeat is a disagreement
        // waiting to happen.
        let size = geometry.layout?.islandRect(expanded: expanded).size
            ?? CGSize(width: RailWindow.collapsedWidth,
                      height: IslandMetrics.collapsedHeight(slotCount: railRecords.count,
                                                            showEyes: prefs.showEyes))
        let islandW = size.width
        let islandH = size.height

        // The island is sized here but the PANEL is sized by relayout() from the
        // same panelHeight() — and host.sizingOptions = [] stops this view from
        // ever pushing a size onto the window (it once grew the panel 224pt off
        // the screen edge that way). Around the island sits transparent slack
        // (slackLeft/slackTop/slackBottom) so the stretch has room instead of clipping.
        //
        // THE STRIP DOES NOT PARTICIPATE IN THE CROSSFADE. Eyes and tiles are single
        // instances pinned to the bezel in both states (see `strip`); only the rows
        // fade. Two reasons: a tile rendered twice runs its one-shot emphasis twice
        // and the invisible copy can eat the pulse, and two eye rows at different
        // positions dissolving into each other is what made the eyes "snap".
        //
        // The rows are laid out ONCE at their final width and revealed by a growing
        // clip. Laying them out at the animating width would re-wrap text on every
        // frame — the "clipped, mangled rows" failure.
        island(edge: edge, expanded: expanded)
        .frame(width: islandW, height: islandH, alignment: RailView.islandAlignment(edge))
        .clipShape(IslandShape(tipRadius: expanded ? 16 : 8, edge: edge))
        .background(islandFill(expanded: expanded, edge: edge))
        .overlay(
            IslandShape(tipRadius: expanded ? 16 : 8, edge: edge)
                .stroke(Palette.confirm, lineWidth: 1.5)
                .opacity(rimOpacity)
                .allowsHitTesting(false)
        )
        // NO island rotation. DESIGN-V2's "tip 4° toward the tile that needs you" is
        // geometrically incompatible with "fused flush to the screen edge": rotating
        // a bar of height h about ANY point on its right edge swings the far corner
        // outward by (h/2)·sin θ — 6.5pt at 186pt tall — and outward is off-screen,
        // where the window clips it. That was the "tilted and cut off" island. The
        // lean lives in the tiles now (see `strip`), moving INTO the capsule's own
        // padding, where it cannot clip. perch-check's no-clip assertion holds this.
        //
        // Stretch DOWNWARD from the pinned top: an upward stretch needs headroom
        // above the island, and headroom above makes the anchor depend on height.
        // Only the rail and its hover overview stretch. An explicit surface is sized
        // to its content and may already be using the full height the screen has, so
        // a 1.08 stretch there has nowhere to go but off the panel — a 640pt See All
        // bulged 51pt past the window edge and got sliced. It is also the wrong
        // gesture: a celebration should not shove the list somebody is reading.
        .scaleEffect(y: surfaceIsExplicit ? 1.0 : stretchY, anchor: .top)
        // Pin the island's WELDED corner (or edge) inside a panel whose size never
        // changes on hover. Both together are what keep it welded: a fixed anchor in a
        // fixed coordinate space. Either alone is not enough — with the panel resizing,
        // SwiftUI animated this same layout in local coordinates and the island slid in
        // from 224pt inboard.
        //
        // This alignment MUST follow the placement. Left at .topTrailing it pinned the
        // bottom placement's pill to the top of a 354pt panel — the island was computed
        // at the screen's bottom edge and drawn 300pt above it — and pushed the top
        // placement's pill ~97pt right of its own centre. Both were invisible to the
        // analytic checks, which assert on the computed rect: the probe and the pixels
        // disagreed, which is exactly the class of bug perch-bezel exists for.
        .padding(RailView.slackEdge(geometry.edge), RailWindow.slackTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: RailView.islandAlignment(geometry.edge))
        .animation(RailWindow.sizeAnimation(expanding: expanded), value: expanded)
        .animation(RailWindow.sizeAnimation(expanding: expanded), value: islandW)
        .onChange(of: store.queueClearTick) { _, _ in
            // Celebration = endings only, once, <=900ms, env kill switch.
            guard festivity else { return }
            eyes.celebrate()
            withAnimation(.easeInOut(duration: 0.45)) { stretchY = 1.08 }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                withAnimation(.easeInOut(duration: 0.45)) { stretchY = 1.0 }
            }
        }
    }

    /// The silhouette's fill, per the Appearance setting.
    ///
    /// Glass is a real `.ultraThinMaterial`, not a translucent colour: a material
    /// blurs what is behind it, and without the blur the wallpaper's own contrast
    /// comes straight through and 10.5pt secondary text becomes unreadable over a
    /// bright photo. The dark scrim on top of it is what keeps white type legible —
    /// dropped, this looked beautiful over a dark wallpaper and illegible over a
    /// light one, which is exactly the class of bug the owner's friend's machine
    /// would have found.
    ///
    /// Solid stays byte-for-byte what shipped: one flat near-black fill.
    @ViewBuilder
    private func islandFill(expanded: Bool, edge: IslandEdge) -> some View {
        let shape = IslandShape(tipRadius: expanded ? 16 : 8, edge: edge)
        switch prefs.appearance {
        case .solid:
            shape.fill(Color(white: 0.05))
        case .glass:
            shape
                .fill(.ultraThinMaterial)
                .overlay(shape.fill(Color(white: 0.06).opacity(0.55)))
        }
    }

    /// Which side of the panel carries the rounding-headroom slack: always the side
    /// the island is welded to.
    static func slackEdge(_ edge: IslandEdge) -> Edge.Set {
        switch edge {
        // A vertical edge welds along X, so this vertical padding is pure rounding
        // headroom and cancels against the panel's own slackTop.
        case .right, .left: return .top
        // A horizontal edge welds along Y — the SAME axis this padding acts on. Four
        // points of it pushed the island four points down from the physical top of the
        // display, which is the thin line the owner saw above the notch pill: the
        // silhouette was no longer touching the bezel. There is nothing to reserve on
        // the welded side.
        case .top, .bottom: return []
        }
    }

    /// Where the island's content is pinned inside its frame — the corner or edge
    /// that must not move when the island grows.
    static func islandAlignment(_ edge: IslandEdge) -> Alignment {
        switch edge {
        case .right: return .topTrailing
        case .left: return .topLeading
        case .top: return .top
        case .bottom: return .bottom
        }
    }

    /// The island's content, composed for its edge.
    ///
    /// VERTICAL edges keep the original arrangement: the strip welded to the bezel in
    /// a ZStack, the surface revealed beside it. HORIZONTAL edges cannot do that — a
    /// row of cubes and a column of rows do not overlap — so the strip and the surface
    /// stack perpendicular to the edge, cubes ON the edge and content hanging off it.
    /// That is also what makes the top placement read as the notch growing downward.
    @ViewBuilder
    private func island(edge: IslandEdge, expanded: Bool) -> some View {
        switch edge {
        case .right, .left:
            ZStack(alignment: RailView.islandAlignment(edge)) {
                rows
                    .opacity(expanded ? 1 : 0)
                    // Rows arrive WITH the wall, not in place — mirrored for the left
                    // edge so they still slide out of the bezel rather than into it.
                    .offset(x: expanded ? 0 : (edge == .right ? 6 : -6))
                    .animation(RailWindow.fadeAnimation(expanding: expanded), value: expanded)
                strip
            }
        case .top:
            VStack(spacing: 0) {
                // The notch's own band: the silhouette covers it so the pill fuses
                // with the cutout, but nothing may be DRAWN in it — those pixels are
                // behind a hole in the display.
                if let inset = geometry.layout?.notchInset, inset > 0 {
                    Color.clear.frame(height: inset)
                }
                strip
                if expanded {
                    rows
                        .opacity(1)
                        .animation(RailWindow.fadeAnimation(expanding: true), value: expanded)
                }
            }
        case .bottom:
            VStack(spacing: 0) {
                if expanded {
                    rows
                        .opacity(1)
                        .animation(RailWindow.fadeAnimation(expanding: true), value: expanded)
                }
                strip
            }
        }
    }

    // MARK: The strip — eyes + tiles, welded to the bezel in BOTH states

    /// A tile's position IS its identity, so the column never moves, never
    /// reorders, never compacts, and never disappears. Expanding used to hide it and
    /// substitute position-free roster chips, which taught the user the opposite.
    ///
    /// Tiles are a MAP. The signal rows beside them are a QUEUE (priority-ordered).
    /// The map is what keeps the display honest; the queue answers "what next".
    /// The cubes Perch actually draws on the strip, and how many it could not fit.
    ///
    /// A horizontal edge has a fraction of the room a vertical one does — the top
    /// placement has to stay notch-sized or it stops reading as a notch — so the
    /// strip shows what fits and the rest become a "+N" pip. Nothing disappears: the
    /// expanded overview lists every session, hidden ones included. This also retires
    /// the old vertical-edge bug where a fleet past ~35 cubes ran off the screen.
    private var stripRecords: (shown: [SessionRecord], hidden: Int) {
        let all = railRecords
        let cap = geometry.layout?.visibleCubeCount ?? all.count
        guard cap < all.count else { return (all, 0) }
        return (Array(all.prefix(cap)), all.count - cap)
    }

    /// "+N", for the cubes that did not fit. Tapping it opens the roster, which is
    /// the only place they all exist.
    private func overflowPip(_ hidden: Int) -> some View {
        Text("+\(hidden)")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.7))
            .frame(width: RailWindow.tileH, height: RailWindow.tileH)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.12)))
            .contentShape(Rectangle())
            .onTapGesture {
                interaction.pin()
                syncExpansion()
            }
            .accessibilityLabel("\(hidden) more sessions")
    }

    private var strip: some View {
        let edge = geometry.edge
        let (shown, hidden) = stripRecords
        // Along the edge, whichever axis that is. The cube's own size, its pitch and
        // the face's row are identical in every placement — only the direction of the
        // stacking changes, so this is one layout expressed twice rather than two.
        return AxisStack(horizontal: edge.isHorizontal,
                         spacing: prefs.showEyes ? RailWindow.eyeGap : 0) {
            // The face is one instance in both island states (see the note above), so
            // this is the only place it exists — switching it off here also removes
            // the row from IslandMetrics.collapsedHeight, and RailWindow stops the
            // 15Hz eye model. Hiding the view alone would keep paying for it.
            if prefs.showEyes {
                EyesView(eyes: eyes)
                    // EyesView is greedy along its own axis (maxWidth: .infinity), which
                    // centres the face in a 36pt vertical strip and is exactly right
                    // there. Sideways it ate the whole pill and pushed the cubes off the
                    // end of the silhouette, where the window clipped them. Pin it to the
                    // same width the extent arithmetic allocates.
                    .frame(width: edge.isHorizontal ? IslandMetrics.faceWidth : nil)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        interaction.pin()
                        syncExpansion()
                    }
            }
            AxisStack(horizontal: edge.isHorizontal, spacing: RailWindow.tileGap) {
                ForEach(shown) { record in
                    let slot = record.slot
                    let hovered = store.hoveredSlotID == slot.id
                    TileView(
                        slot: slot,
                        now: store.now,
                        pinned: record.pinned,
                        focusedTerminal: store.focusedSlotID == slot.id,
                        edge: edge,
                        onTap: {
                            interaction.select(slot.id)
                            syncExpansion()
                        },
                        consumeEmphasis: { store.consumeEmphasis(slot.id) }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(hovered ? 0.35 : 0), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .opacity(tileIncludedByLens(slot) ? 1 : 0.22)
                    // The lean: whatever the cursor is on leans 2pt out of the wall.
                    // It moves into the capsule's 6pt padding, so unlike rotating the
                    // capsule it can never clip.
                    //
                    // The HEAD OF THE ATTENTION QUEUE used to lean too, permanently.
                    // At rest that does not read as "this one wants you" — a single
                    // cube sitting 2pt left of a column of others reads as a
                    // misaligned cube, which is what the owner reported on
                    // 2026-08-20. Colour and the glyph already carry that meaning.
                    // The lean is now purely a response to the cursor, which is the
                    // only case where a 2pt shift is legible as motion rather than
                    // as a defect.
                    // The lean pushes OUT of the wall, so its direction is the
                    // placement's, not always -x. It moves into the capsule's own
                    // padding, where it cannot clip.
                    .offset(x: hovered ? RailView.leanOffset(edge).width : 0,
                            y: hovered ? RailView.leanOffset(edge).height : 0)
                    .animation(.easeInOut(duration: 0.2), value: hovered)
                }
                if hidden > 0 { overflowPip(hidden) }
            }
            // The spacer pushes the cubes to the top of a VERTICAL rail, which has
            // slack to give. Sideways it costs a full `eyeGap` of stack spacing that
            // railExtent() does not allocate, and on a crowded pill — where content
            // equals the pill exactly — SwiftUI recovered those 8pt by squeezing the
            // face, so the first eye lost half of itself off the end.
            if !edge.isHorizontal { Spacer(minLength: 0) }
        }
        // The extent padding must be the SAME number railExtent() allocates, or the
        // strip and the silhouette sized from it disagree — which is how the eyes
        // ended up clipped by the pill's rounded end.
        .padding(edge.isHorizontal ? .horizontal : .vertical,
                 IslandMetrics.railEndPad(horizontal: edge.isHorizontal))
        .padding(edge.isHorizontal ? .vertical : .horizontal, RailWindow.padH)
        .frame(width: edge.isHorizontal ? nil : RailWindow.collapsedWidth,
               height: edge.isHorizontal ? RailWindow.collapsedWidth : nil,
               alignment: edge.isHorizontal ? .leading : .top)
    }

    /// Which way a hovered cube leans: away from the welded wall, 2pt.
    static func leanOffset(_ edge: IslandEdge) -> CGSize {
        switch edge {
        case .right: return CGSize(width: -2, height: 0)
        case .left: return CGSize(width: 2, height: 0)
        case .top: return CGSize(width: 0, height: 2)
        case .bottom: return CGSize(width: 0, height: -2)
        }
    }

    // MARK: The unified surface — overview, pinned detail, and rename

    private var rows: some View {
        Group {
            switch interaction.state {
            case let .pinnedDetail(id), let .rename(id),
                 let .libraryDetail(id), let .libraryRename(id):
                if let record = allRecords.first(where: { $0.id == id }) {
                    // Sized to the card's measured content; scrolls only if the
                    // display could not give it that much (SurfaceScroll).
                    SurfaceScroll { detail(record) }
                } else { overview(pinned: true) }
            case .library:
                SessionLibraryView(
                    records: allRecords,
                    now: store.now,
                    onSelect: { id in interaction.select(id); syncExpansion() },
                    onBack: { interaction.back(); syncExpansion() },
                    onCollapse: collapse
                )
            case .pinnedOverview:
                overview(pinned: true)
            case .welcome:
                SurfaceScroll { WelcomeView(onDismiss: collapse) }
            case .settings:
                SurfaceScroll {
                    SettingsView(onDismiss: collapse,
                                 onShowTour: { interaction.showWelcome(); syncExpansion() })
                }
            case .collapsed, .transientOverview:
                overview(pinned: false)
            }
        }
        .padding(.vertical, RailWindow.padV)
        // The gutter reserved for the cube strip belongs on whichever side the strip
        // is actually on. On a HORIZONTAL edge the strip is above or below, not beside,
        // so reserving 44pt of width for it left the rows visibly shoved to one side
        // with dead space against the far wall.
        .padding(.leading, rowsInset(leading: true))
        .padding(.trailing, rowsInset(leading: false))
        // The SAME resolved height the panel used. Recomputing it here is what let
        // the two disagree; see IslandGeometryModel.
        .frame(
            width: libraryMode ? RailWindow.libraryWidth : RailWindow.expandedWidth,
            height: geometry.expandedHeight,
            alignment: .top
        )
    }

    private func rowsInset(leading: Bool) -> CGFloat {
        let gutter = RailWindow.railStripW + RailWindow.railGutter
        let text = RailWindow.padH + 4
        switch geometry.edge {
        case .right: return leading ? text : gutter
        case .left: return leading ? gutter : text
        case .top, .bottom: return text
        }
    }

    private func overview(pinned: Bool) -> some View {
        let overviewRecords = history.overviewRecords(liveSlots: store.slots, now: store.now)
        let currentRecords = railRecords
        let recentRecords = overviewRecords.filter { !$0.isLive && !$0.pinned }
        let nativeTitles = Dictionary(uniqueKeysWithValues: overviewRecords.compactMap { record in
            record.history.title.map { (record.id, $0) }
        })
        return UnifiedOverviewView(
            rows: SessionOverviewPresentation.rows(
                for: currentRecords.map(\.slot),
                pinnedIDs: Set(currentRecords.filter(\.pinned).map(\.id)),
                nativeTitles: nativeTitles,
                now: store.now
            ),
            recentlyClosedRows: SessionOverviewPresentation.rows(
                for: recentRecords.map(\.slot),
                recentlyClosedIDs: Set(recentRecords.map(\.id)),
                nativeTitles: nativeTitles,
                now: store.now
            ),
            now: store.now,
            pinned: pinned,
            totalRemembered: allRecords.count,
            hoveredSessionID: store.hoveredSlotID,
            lens: $overviewLens,
            onSelect: { slot in
                interaction.select(slot.id)
                syncExpansion()
            },
            onShowAll: { interaction.showLibrary(); syncExpansion() },
            onCollapse: collapse
        )
    }

    private func tileIncludedByLens(_ slot: Slot) -> Bool {
        switch interaction.state {
        case .transientOverview, .pinnedOverview:
            return overviewLens.matches(
                SessionPresentation.displayState(for: slot, now: store.now)
            )
        default:
            return true
        }
    }

    @ViewBuilder
    private func detail(_ record: SessionRecord) -> some View {
        let id = record.id
        let renaming = interaction.state == .rename(id) || interaction.state == .libraryRename(id)
        UnifiedDetailView(
            slot: record.slot,
            nativeTitle: record.history.title,
            now: store.now,
            isRenaming: renaming,
            historicalClosed: !record.isLive,
            resumable: record.isResumable,
            pinnedSession: record.pinned,
            actionMessage: store.focusMessage,
            onBack: { interaction.back(); syncExpansion() },
            onCollapse: collapse,
            onBeginRename: { interaction.beginRename(); syncExpansion() },
            onCancelRename: { interaction.cancelRename(); syncExpansion() },
            onSaveRename: { value in
                guard Prefs.shared.setAlias(value, for: record.file) else { return false }
                interaction.finishRename(); syncExpansion(); return true
            },
            onOpen: {
                if record.isLive { onOpen(record.slot) } else { onResume(record.history) }
            },
            onTogglePin: { Prefs.shared.togglePinned(sessionID: id) },
            onSnooze: { store.snooze(id, seconds: 900); interaction.back(); syncExpansion() },
            onDismiss: { store.dismiss(id); interaction.back(); syncExpansion() }
        )
    }

    private var allRecords: [SessionRecord] { history.allRecords(liveSlots: store.slots) }
    private var railRecords: [SessionRecord] {
        history.railRecords(liveSlots: store.slots, now: store.now)
    }
    private var libraryMode: Bool {
        switch interaction.state {
        case .library: return true
        default: return false
        }
    }

    /// A surface the user clicked into (card, See All, greeting) rather than hovered.
    /// Mirrors `RailWindow.currentSurface`; both read the same coordinator state.
    private var surfaceIsExplicit: Bool {
        switch interaction.state {
        case .collapsed, .transientOverview, .pinnedOverview: return false
        case .pinnedDetail, .rename, .library, .libraryDetail, .libraryRename, .welcome,
             .settings:
            return true
        }
    }

    private func collapse() {
        interaction.collapse()
        syncExpansion()
    }

    private func syncExpansion() {
        let expanded = interaction.state != .collapsed
        if store.islandExpanded != expanded { store.islandExpanded = expanded }
    }

    /// Waiting escalation ceiling: steady amber rim at 10min, gentle breathe
    /// at 30min (one breath per 60s). Never red. Never faster.
    private var rimOpacity: Double {
        let w = store.oldestWait
        if w > 1800 {
            let phase = store.now.timeIntervalSinceReferenceDate
            return 0.45 + 0.15 * sin(2 * .pi * phase / 60)
        }
        if w > 600 { return 0.45 }
        return 0
    }
}

// MARK: - Rail window (the island panel)

/// The island: a notch-like capsule fused to the RIGHT screen edge, top
/// anchored, growing downward on expansion. Invisible when no agents exist
/// (no agents -> no island -> bird flew away).
@MainActor
final class RailWindow {
    // The numbers themselves live in IslandMetrics (Geometry.swift), where they
    // can be exercised without a window, a display, or an unlocked console. These
    // forward so every existing RailWindow.<metric> call site keeps working, and
    // so there is still exactly one definition of each.
    static let collapsedWidth = IslandMetrics.collapsedWidth
    static let expandedWidth = IslandMetrics.expandedWidth
    static let libraryWidth = IslandMetrics.libraryWidth
    static let libraryHeight = IslandMetrics.libraryHeight
    static let welcomeHeight = IslandMetrics.welcomeHeight
    static var railStripW: CGFloat { collapsedWidth }
    static let railGutter = IslandMetrics.railGutter

    static let padV = IslandMetrics.padV
    static let padH = IslandMetrics.padH
    static let eyeH = IslandMetrics.eyeH
    static let eyeGap = IslandMetrics.eyeGap
    static let tileH = IslandMetrics.tileH
    static let tileGap = IslandMetrics.tileGap
    static let expandedRowH = IslandMetrics.expandedRowH
    static let minGrow = IslandMetrics.minGrow

    // MARK: Motion policy

    /// Hover motion is a direct response to the user's own cursor, so unlike the
    /// queue-clear celebration it is NOT gated by PERCH_FESTIVITY and not
    /// charged to the 2s emphasis budget — those govern *unsolicited* motion.
    /// Killing this would read as broken, not calm. It IS gated by the system
    /// Reduce Motion setting (read live; people toggle it) and by PERCH_MOTION=off,
    /// which restores byte-for-byte instant geometry for tests.
    static var motionEnabled: Bool {
        ProcessInfo.processInfo.environment["PERCH_MOTION"] != "off"
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    static let expandDuration: TimeInterval = 0.18
    static let collapseDuration: TimeInterval = 0.16

    /// dampingFraction 0.9: enough spring to feel alive, not enough to overshoot.
    /// Overshoot would push pixels past the bezel, where the window clips them.
    static func sizeAnimation(expanding: Bool) -> Animation? {
        guard motionEnabled else { return nil }
        return .spring(response: expanding ? 0.28 : 0.24, dampingFraction: 0.9,
                       blendDuration: 0)
    }
    static func fadeAnimation(expanding: Bool) -> Animation? {
        guard motionEnabled else { return nil }
        return expanding
            ? .easeOut(duration: 0.10).delay(0.08)
            : .easeIn(duration: 0.10)
    }

    private let panel: NSPanel
    private weak var store: SessionStore?
    private let history: SessionHistoryStore
    private var cancellables = Set<AnyCancellable>()
    let eyes = EyeModel()
    let interaction = PerchInteractionCoordinator()
    /// The resolved island size. relayout() writes it; RailView reads it.
    let geometry = IslandGeometryModel()
    /// Which terminal the user is in, refreshed on app switches and on hover.
    let focus = FocusPresence()

    private var hoverTimer: Timer?
    private var collapseAt: Date?
    /// When the cursor entered the edge zone, for the hide-until-hovered dwell.
    private var revealedAt: Date?
    /// Where the island sits when collapsed. Recomputed on every relayout and
    /// read by hoverZone, which must stay independent of the expansion state.
    private var collapsedRect: NSRect = .zero
    /// Where the island is drawn when expanded. Same top-right corner as
    /// collapsedRect, larger in both axes.
    private var expandedRect: NSRect = .zero
    /// Lets the state sink see the .welcome -> anything edge, which is when the
    /// greeting counts as seen (the reducer itself stays pure).
    private var lastInteractionState = PerchInteractionCoordinator.State.collapsed

    /// The island lives on the RIGHTMOST display - "fused to the screen edge".
    /// NEVER NSScreen.main: .main follows keyboard focus, so on this machine's
    /// three displays every relayout while the user's focus moved teleported
    /// the island to another screen's right edge - i.e. a display seam, i.e.
    /// "stuck in the middle of the screen". Pinned once; re-pinned only when
    /// the display arrangement itself changes.
    private(set) var pinnedScreen: NSScreen

    /// PERCH_SCREEN picks the host display: `rightmost` (default), `built-in`,
    /// or `mouse` (whichever display the cursor is on right now, resolved once
    /// at launch). Anything unset behaves as before.
    static func pickScreen() -> NSScreen {
        let screens = NSScreen.screens
        let fallback = NSScreen.main ?? screens[0]
        switch ProcessInfo.processInfo.environment["PERCH_SCREEN"] {
        case "built-in":
            return screens.first { $0.frame.origin == .zero } ?? fallback
        case "mouse":
            let loc = NSEvent.mouseLocation
            return screens.first { $0.frame.contains(loc) } ?? fallback
        default:
            return screens.max(by: { $0.frame.maxX < $1.frame.maxX }) ?? fallback
        }
    }

    init(store: SessionStore, history: SessionHistoryStore) {
        self.store = store
        self.history = history
        self.pinnedScreen = RailWindow.pickScreen()
        let islandPanel = IslandPanel(
            contentRect: NSRect(x: 0, y: 0, width: RailWindow.collapsedWidth, height: 96),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel = islandPanel
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        let host = FirstMouseHostingView(rootView: RailView(
            store: store,
            history: history,
            eyes: eyes,
            interaction: interaction,
            geometry: geometry,
            onOpen: { [weak self] slot in self?.open(slot) },
            onResume: { [weak self] session in self?.resume(session) }
        ))
        // Belt and braces with RailView's flexible frame: an empty sizingOptions
        // set means the hosting view never propagates a content size to the
        // window, so relayout() is the only thing that can move the island.
        host.sizingOptions = []
        panel.contentView = host

        islandPanel.onEvent = { [weak self] kind, location in
            guard let self else { return }
            if RailWindow.debugHover {
                print("[Perch] panel event \(kind) at \(Int(location.x)),\(Int(location.y)) "
                    + "ignoresMouse=\(self.panel.ignoresMouseEvents)")
                fflush(stdout)
            }
            guard kind == .rightClick else { return }
            if let id = self.slotUnderCursor(location),
               let slot = self.store?.slots.first(where: { $0.id == id }),
               let store = self.store {
                SessionMenu.show(for: slot, store: store, at: location, in: self.panel)
                return
            }
            // No cube under the cursor: rail-level verbs (the tour, tidying).
            // The same inset rect test pollHover uses, so right-click works
            // wherever hover works — collapsed (the eyes row) and expanded alike.
            guard let store = self.store,
                  self.islandRect.insetBy(dx: -2, dy: -2).contains(location) else { return }
            RailMenu.show(at: location, in: self.panel,
                          interaction: self.interaction, store: store)
        }
        islandPanel.onEscape = { [weak self] in
            guard let self else { return }
            self.interaction.escape()
            self.syncExpansion()
        }

        eyes.islandCenterProvider = { [weak self] in
            guard let self else { return .zero }
            // collapsedRect, not panel.frame: the panel is taller during the
            // collapse tail, and deriving the face from it made the pupils twitch
            // every time the island closed. The island's top-right corner is the
            // one fixed point in the whole layout.
            let f = self.collapsedRect == .zero ? self.panel.frame : self.collapsedRect
            // The face sits top-right of the island (near the bezel edge).
            return CGPoint(x: f.maxX - 18, y: f.maxY - RailWindow.padV - RailWindow.eyeH / 2)
        }
        eyes.allQuietProvider = { [weak store] in
            guard let store else { return true }
            return !store.slots.contains { s in
                guard let f = s.file else { return false }
                return f.event == .working || f.event == .needsInput || f.event == .blocked
            }
        }
        syncEyes()
        focus.start()
        focus.$focusedTTY
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncFocusedSlot() }
            .store(in: &cancellables)

        // SwiftUI .onHover tracking areas go stale when the panel's frame
        // animates (= the "stuck-open island" bug), so hover is polled at
        // 15Hz instead: inside -> expand now; outside -> collapse after a
        // 250ms grace. Deterministic.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pollHover() }
        }

        // `.receive(on: RunLoop.main)` is load-bearing, not ceremony. @Published
        // fires from willSet, so a sink that reads the property back gets the
        // PRE-change value: relayout() saw islandExpanded == false while
        // expanding, computed a collapsed frame, and returned early as a no-op —
        // leaving SwiftUI to draw expanded content into a 36pt window. Hopping
        // one runloop pass means relayout() always reads committed state.
        store.$slots
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let store = self.store else { return }
                self.eyes.poke()
                self.eyes.dilated = !store.attentionQueue.isEmpty
                // The tty->session mapping depends on BOTH sides. It used to be
                // recomputed only when the focused tty changed, so a session that
                // appeared (or had its handle filled in) a moment AFTER the tty was
                // resolved never got the marker — and since the tty never changed
                // again, it never would. That is what made the marker look stuck on the
                // previous session until the cursor visited the rail.
                self.syncFocusedSlot()
                self.relayout()
            }
            .store(in: &cancellables)

        store.$islandExpanded
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)

        history.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)

        Prefs.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncEyes()
                self?.relayout()
            }
            .store(in: &cancellables)

        interaction.$state
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                if self.lastInteractionState == .welcome, state != .welcome {
                    Prefs.shared.markWelcomeSeen()
                }
                self.lastInteractionState = state
                self.syncExpansion()
                self.relayout()
                if case .rename = state {
                    self.panel.makeKeyAndOrderFront(nil)
                } else if case .libraryRename = state {
                    self.panel.makeKeyAndOrderFront(nil)
                } else if self.panel.isKeyWindow {
                    self.panel.resignKey()
                }
            }
            .store(in: &cancellables)

        store.$now
            .throttle(for: .seconds(60), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)

        // Hovering a row or tile changes no geometry, so it produces no relayout —
        // which would make it invisible to the checker. Probe it explicitly instead,
        // so "the detail changed and the island did NOT move" is machine-checkable.
        store.$hoveredSlotID
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.probe("hover-target") }
            .store(in: &cancellables)

        // The focused-session marker changes NOTHING about geometry, so it produced no
        // relayout and therefore no probe record — which made it unobservable from
        // outside the app: a checker (or a diagnosis) could only see whatever the last
        // relayout happened to capture. Same reasoning as hover-target above.
        store.$focusedSlotID
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.probe("focus-target") }
            .store(in: &cancellables)

        // NOTHING TO POLL WITH THE SCREEN OFF.
        //
        // Measured on this machine before this existed: 6.4% of one core with the
        // display asleep and the cursor parked away — a hover poll at 15Hz looking for
        // a cursor nobody can move, plus the eye model's three timers animating a face
        // nobody can see. For a widget whose whole pitch is being calm on a laptop
        // bezel, that is a bug even though nothing looks wrong.
        //
        // Session sensing is NOT paused: sessions keep changing state while the screen
        // is off, and the rail must be truthful the instant it comes back.
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification,
                              object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.setUIPolling(false) }
        }
        workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                              object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.setUIPolling(true)
                // The history scan is skipped while the screen is off, so catch up NOW
                // rather than up to a minute later — the rail must be truthful the
                // instant the user can see it.
                self.history.refresh()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pinnedScreen = RailWindow.pickScreen()
                self.relayout()
            }
        }
        maybeShowWelcome()
        maybeOpenSurfaceForVerification()
        // The sleep/wake NOTIFICATIONS only fire on a transition, so a Perch that
        // launches (or is reinstalled) while the display is already asleep would poll
        // at 15Hz until the user came back. Ask the display directly at startup.
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { setUIPolling(false) }
        relayout()
    }

    /// PERCH_SURFACE=card|seeall opens that surface on launch, for the optical
    /// checker — the same kind of knob as PERCH_WELCOME=show.
    ///
    /// It exists because a card and See All are reached only by CLICKING, and a
    /// script cannot click: synthetic `CGEventPost` clicks are dropped unless the
    /// driving process holds Accessibility trust, so the two surfaces most likely to
    /// mis-size were also the two nothing could photograph. That is precisely how
    /// the card-clipped-at-one-cube bug survived. Cursor warping needs no trust, so
    /// hover was always verifiable and hover was always the part that worked.
    ///
    /// Only ever honoured alongside PERCH_SCENARIO, so it cannot alter a real
    /// session's rail.
    private func maybeOpenSurfaceForVerification() {
        let env = ProcessInfo.processInfo.environment
        guard env["PERCH_SCENARIO"] != nil, let want = env["PERCH_SURFACE"] else { return }
        // The rail is empty during init — history merges the scenario's slots on a
        // later tick — so a card cannot be selected yet. One hop, then open.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, let store = self.store else { return }
            switch want {
            case "card":
                guard let first = self.history.railRecords(liveSlots: store.slots,
                                                          now: store.now).first
                else { return }
                self.interaction.select(first.id)
            case "seeall":
                self.interaction.pin()
                self.interaction.showLibrary()
            case "settings":
                self.interaction.showSettings()
            default:
                break
            }
            self.syncExpansion()
        }
    }

    /// The one-shot first-run greeting. Not gated on slot count: the registry
    /// fills asynchronously on the first scan tick, so the prefs flag is the
    /// only deterministic proxy for "genuinely fresh install" at this point.
    /// Hard-suppressed under PERCH_SCENARIO and the demo fleet so no check or
    /// demo run ever records "seen". PERCH_WELCOME=show forces it, for the
    /// checker and for anyone who wants the tour again.
    private func maybeShowWelcome() {
        if ProcessInfo.processInfo.environment["PERCH_WELCOME"] == "show" {
            interaction.showWelcome()
            return
        }
        guard ProcessInfo.processInfo.environment["PERCH_SCENARIO"] == nil,
              !(store?.demo ?? false),
              Prefs.shared.shouldShowWelcome else { return }
        interaction.showWelcome()
    }

    /// The region whose hover expands the island: the union of the collapsed
    /// island and whatever the panel currently occupies, plus a 6pt margin for
    /// edge wobble.
    ///
    /// Deriving this from `panel.frame` ALONE is a feedback loop: expanding
    /// changes the frame, which changes the test that caused the expansion. The
    /// union makes the zone monotonic - it only ever grows when expanded - so
    /// hovering can never move the trigger out from under the cursor.
    /// The DRAWN island right now — collapsed or expanded, never the panel.
    private var islandRect: NSRect {
        (store?.islandExpanded == true ? expandedRect : collapsedRect)
    }

    private var hoverZone: NSRect {
        // Union of the collapsed island and the island as currently drawn, plus a
        // 6pt margin for edge wobble. Monotonic by construction — the expanded
        // island shares the collapsed one's top-right corner and is larger in both
        // axes — so hovering can never move the trigger out from under the cursor.
        //
        // Derived from the ISLAND, not the panel: the panel is now permanently
        // expanded-sized, so using it would make the trigger 236pt wider than
        // anything visible and expand the island from a fifth of the way across
        // the screen.
        islandRect.union(collapsedRect)
            .insetBy(dx: -IslandMetrics.hoverMargin, dy: -IslandMetrics.hoverMargin)
    }

    /// Frame equality with a 1pt tolerance, because AppKit rounds a window frame
    /// to the backing grid: ask for 142.4pt tall and `panel.frame` reports 143.
    /// Exact comparison therefore NEVER matches, which turned both the idempotent
    /// early-return and the collapse watchdog into no-ops — a 15Hz relayout storm
    /// that the checker exposed as "23 collapse layouts after leaving" where one
    /// was expected. Nothing looked wrong on screen; the number was wrong.
    static func sameFrame(_ a: NSRect, _ b: NSRect, tolerance: CGFloat = 1.0) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    private func rectDesc(_ r: NSRect) -> String {
        "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))"
    }

    // MARK: - Probe (machine-readable geometry for tools/perch-check)

    /// PERCH_PROBE=<path> appends one JSON object per layout decision.
    ///
    /// This exists so a checker — or a model that cannot see the screen — can
    /// assert what the island is actually doing instead of inferring it from the
    /// source. Every bug this file has shipped was invisible in the code and
    /// obvious in these six numbers.
    private static let probePath = ProcessInfo.processInfo.environment["PERCH_PROBE"]

    /// How far the DRAWN island escapes its window, per edge, in points.
    ///
    /// The island is a rect inside the panel, scaled vertically about its top edge
    /// by the celebration stretch.
    /// A window clips its content, so any positive value here is a visibly
    /// sliced corner — the exact defect that made the island look "tilted and
    /// cut off". Composing the transforms and measuring the corners turns that
    /// into a number a test can fail on.
    private func overflow(islandWidth: CGFloat, islandHeight: CGFloat,
                          panel size: NSSize, stretch: CGFloat) -> [String: CGFloat] {
        // Island placement inside the panel: trailing edge, pinned slackTop below
        // the panel's top. This MUST mirror RailView's actual layout — it used to
        // say "vertically centred", which stopped being true when the slack became
        // asymmetric, so the model measured a rectangle that was not on screen.
        let x0 = size.width - islandWidth, x1 = size.width
        let y0 = RailWindow.slackTop, y1 = y0 + islandHeight
        let top = y0                                           // stretch anchors here
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for corner in [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y0),
                       CGPoint(x: x0, y: y1), CGPoint(x: x1, y: y1)] {
            var p = corner
            p.y = top + (p.y - top) * stretch      // celebration stretch, downward
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return ["left": -minX, "right": maxX - size.width,
                "top": -minY, "bottom": maxY - size.height]
    }

    /// Stable machine names for the surfaces, so a check can name what it is looking
    /// at. Deliberately not `String(describing:)`: that would rename every check's
    /// expectation the day someone renames a case.
    private func surfaceName(_ surface: IslandSurface) -> String {
        switch surface {
        case .overview: return "overview"
        case .detail: return "detail"
        case .library: return "library"
        case .welcome: return "welcome"
        case .settings: return "settings"
        }
    }

    private func probe(_ kind: String, extra: [String: Any] = [:]) {
        guard let path = RailWindow.probePath, let store else { return }
        let expanded = store.islandExpanded
        let islandW = expanded ? currentExpandedWidth : RailWindow.collapsedWidth
        let islandH = expanded ? currentExpandedHeight
            : Self.panelHeight(slotCount: railRecords.count,
                               signalCount: store.attentionQueue.count,
                               expanded: false)
        let f = panel.frame
        let vis = pinnedScreen.visibleFrame
        let fullFrame = pinnedScreen.frame
        var record: [String: Any] = [
            "kind": kind,
            "t": Date().timeIntervalSince1970,
            "expanded": expanded,
            // WHICH surface and WHICH placement produced this rect. Without these a
            // failing number cannot be attributed — and worse, a check that opened a
            // surface with PERCH_SURFACE (or forced an edge with PERCH_FORCE_EDGE) had
            // no way to notice the knob had been ignored, so it silently asserted the
            // overview's geometry and passed. A click check also cannot tell "the card
            // opened" from "the click was swallowed" by height alone: the card and the
            // overview are the same height at some fleet sizes, which is exactly how
            // the first-click check read as a failure while the click worked.
            "surface": surfaceName(currentSurface),
            "edge": resolvedEdge.rawValue,
            "visible": panel.isVisible,
            "slots": railRecords.count,
            "signals": store.attentionQueue.count,
            "island": ["w": islandW, "h": islandH],
            "islandRect": ["x": islandRect.minX, "y": islandRect.minY,
                           "w": islandRect.width, "h": islandRect.height],
            "panel": ["x": f.minX, "y": f.minY, "w": f.width, "h": f.height],
            "screen": ["x": vis.minX, "y": vis.minY, "w": vis.width, "h": vis.height],
            // The display's FULL frame, menu-bar row included. The top placement welds
            // to THIS, not to visibleFrame — that is what makes it part of the notch —
            // so a checker holding only visibleFrame measures a 33pt "gap" that is the
            // fusion working as designed.
            "full": ["x": fullFrame.minX, "y": fullFrame.minY,
                     "w": fullFrame.width, "h": fullFrame.height],
            // Flush against the bezel? Must be 0.
            // Flush against the bezel is a property of the ISLAND, not the panel:
            // the panel is permanently expanded-sized and would always read 0.
            "edgeGap": vis.maxX - islandRect.maxX,
            "panelEdgeGap": vis.maxX - f.maxX,
            "hoverZone": ["x": hoverZone.minX, "y": hoverZone.minY,
                          "w": hoverZone.width, "h": hoverZone.height],
            "overflow": overflow(islandWidth: islandW, islandHeight: islandH,
                                 panel: f.size,
                                 // Same rule the view uses: explicit surfaces do not
                                 // celebrate, so measuring them at 1.08 would report
                                 // a clip that cannot happen.
                                 stretch: currentSurface.isExplicit ? 1.0 : 1.08),
            "hoveredSlotID": store.hoveredSlotID ?? NSNull(),
            // The "you are here" marker, so it can be CHECKED and not only
            // photographed: a 3pt bar is easy to look at and hard to assert on, and
            // the interesting part (did it resolve, and to the right session) is a
            // string. `focusOutcome` distinguishes "nothing is focused" from "cannot
            // tell", which is the honest-absence rule this feature turns on.
            "focusedSlotID": store.focusedSlotID ?? NSNull(),
            "focusOutcome": String(describing: focus.lastOutcome),
            "focusedTTY": focus.focusedTTY ?? NSNull(),
            "pinned": store.islandPinned,
            "tileColumn": ["x": islandRect.maxX - RailWindow.railStripW,
                           "y": islandRect.minY, "w": RailWindow.railStripW,
                           "h": islandRect.height],
        ]
        record.merge(extra) { _, new in new }
        guard let data = try? JSONSerialization.data(withJSONObject: record),
              var line = String(data: data, encoding: .utf8) else { return }
        line += "\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// PERCH_DEBUG=1 prints the geometry every time the hover verdict flips.
    /// Layout bugs here are invisible from the code (the last three "root
    /// cause" rewrites were blind guesses); this makes them observable.
    private static let debugHover = ProcessInfo.processInfo.environment["PERCH_DEBUG"] == "1"
    private var lastInside: Bool?

    /// Which session the cursor is over, resolved from geometry rather than from
    /// SwiftUI's `.onHover`.
    ///
    /// Not a testing convenience — `.onHover` is the wrong tool in this panel and
    /// this project already knows it: stale tracking areas are why EXPANSION is
    /// polled (NOTES invariant, "the stuck-open island bug"). The same staleness
    /// applies to sub-hover, and on top of that a warped cursor generates no
    /// mouse-moved events at all, so `.onHover` fires only when a human happens to
    /// drag through. Polling makes it deterministic for both the human and the
    /// checker, from the same constants panelHeight() uses.
    private func slotUnderCursor(_ mouse: NSPoint) -> String? {
        guard let store, store.islandExpanded else { return nil }
        let r = islandRect
        guard r.contains(mouse) else { return nil }
        let edge = geometry.edge
        if edge.isHorizontal {
            return slotUnderCursorHorizontal(mouse, island: r)
        }
        let contentTop = r.maxY - (RailWindow.padV + RailWindow.eyeH + RailWindow.eyeGap)
        // Above the content (i.e. over the eye row) is not a session. Guarding only
        // `i >= 0` does NOT catch this: Swift truncates toward zero, so a cursor
        // half a row ABOVE the first tile computes i = Int(-0.5) = 0 and reports the
        // first session. The face is not a tile.
        let dy = contentTop - mouse.y
        guard dy >= 0 else { return nil }
        let stripSide = edge == .right
            ? mouse.x >= r.maxX - RailWindow.railStripW
            : mouse.x <= r.minX + RailWindow.railStripW
        if stripSide {
            // The pinned tile column: 24pt tiles on a 30pt pitch.
            let records = railRecords
            let shown = min(records.count, geometry.layout?.visibleCubeCount ?? records.count)
            let i = Int(dy / (RailWindow.tileH + RailWindow.tileGap))
            // The "+N" pip sits after the last cube and is not a session, so it must
            // not resolve to the first hidden one.
            guard i < shown else { return nil }
            return records[i].id
        }
        // The expanded roster uses the exact same order and 30pt pitch as the
        // rail. This is the core cube-to-row identity promise. The roster scrolls
        // (M-APP-7), so translate the cursor through the live scroll offset —
        // without this, scrolling makes hover and right-click target the wrong rows.
        let records = railRecords
        let i = Int((dy + RailScrollState.shared.overviewOffset) / RailWindow.expandedRowH)
        guard i >= 0, i < records.count else { return nil }
        return records[i].id
    }

    static var revealDwell: TimeInterval { RevealPolicy.dwell }

    /// How stale the focused-terminal answer may be WHILE the cursor is on the island.
    /// Fast enough that switching tabs and glancing at the rail shows the new session;
    /// slow enough that one Apple Event per 700ms is the whole cost, and only while
    /// somebody is actually looking. Entering re-asks immediately (maxAge 0).
    static let hoverFocusFreshness: TimeInterval = 0.7

    /// Applies "hide until hovered" and reports whether the island may expand.
    ///
    /// Attention overrides the setting: a session that is waiting on the user is a
    /// debt, and hiding a debt is the one thing this app must never do. Pinned
    /// surfaces override it too — the user is reading something.
    private func updateHiddenState(inside: Bool, store: SessionStore) -> Bool {
        let decision = RevealPolicy.decide(
            hideUntilHover: Prefs.shared.hideUntilHover,
            inside: inside,
            attentionWaiting: !store.attentionQueue.isEmpty,
            pinned: store.islandPinned || interaction.state.isPinned,
            revealedAt: revealedAt,
            now: Date())
        revealedAt = decision.revealedAt
        if panel.alphaValue != decision.alpha {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = RailWindow.motionEnabled ? decision.fadeDuration : 0
                panel.animator().alphaValue = decision.alpha
            }
        }
        return decision.mayExpand
    }

    /// Which cube or row the cursor is over, on a HORIZONTAL edge.
    ///
    /// The vertical version derives the cube from `dy` and tests for the strip with
    /// `mouse.x >= maxX - stripW`, because on a vertical rail the cubes are a column at
    /// the bezel. On the top or bottom edge they are a ROW, so that math answered with
    /// whatever session index the vertical distance happened to produce — the owner saw
    /// it as "wherever my mouse is, it highlights whatever is an inch below it".
    ///
    /// Same constants as the strip actually lays out with (`railEndPad`, `faceWidth`,
    /// `eyeGap`, the 30pt pitch), so the hit region and the drawing cannot drift.
    private func slotUnderCursorHorizontal(_ mouse: NSPoint, island r: NSRect) -> String? {
        let layout = geometry.layout
        let notchInset = layout?.notchInset ?? 0
        let records = railRecords
        let shown = min(records.count, layout?.visibleCubeCount ?? records.count)
        let stripDepth = notchInset + IslandMetrics.railThickness
        let inStrip = geometry.edge == .top
            ? mouse.y >= r.maxY - stripDepth
            : mouse.y <= r.minY + stripDepth

        if inStrip {
            let endPad = IslandMetrics.railEndPad(horizontal: true)
            let face = Prefs.shared.showEyes
                ? IslandMetrics.faceWidth + IslandMetrics.eyeGap : 0
            // The strip is CENTRED in the island, not leading-aligned: its frame takes
            // its natural width and the enclosing VStack centres it. That is also why
            // the cubes do not jump when the pill widens on hover — pill and strip are
            // both centred on the notch, so the offsets cancel — but it means the hit
            // test has to start from the same centred origin the drawing uses.
            let drawn = shown + ((layout?.hasCubeOverflow ?? false) ? 1 : 0)
            let natural = IslandMetrics.railExtent(cubeCount: drawn,
                                                   showEyes: Prefs.shared.showEyes,
                                                   horizontal: true)
            let stripLeft = r.minX + max(r.width - natural, 0) / 2
            let dx = mouse.x - (stripLeft + endPad + face)
            guard dx >= 0 else { return nil }       // over the face, which is not a tile
            let i = Int(dx / (RailWindow.tileH + RailWindow.tileGap))
            guard i < shown else { return nil }     // the "+N" pip is not a session
            return records[i].id
        }

        // The surface hangs off the strip, and its rows are an ordinary vertical list —
        // the cube-to-row PITCH promise is a vertical-edge property (PROJECT.md
        // invariant 10), but the order and this cross-highlight still hold.
        let rowsTop = geometry.edge == .top
            ? r.maxY - stripDepth - RailWindow.padV
            : r.minY + stripDepth + RailWindow.padV + CGFloat(records.count) * RailWindow.expandedRowH
        let dy = rowsTop - mouse.y
        guard dy >= 0 else { return nil }
        let i = Int((dy + RailScrollState.shared.overviewOffset) / RailWindow.expandedRowH)
        guard i >= 0, i < records.count else { return nil }
        return records[i].id
    }

    /// Poll-driven hover: inside -> expand immediately; outside -> collapse
    /// after 250ms grace so the island never sticks open and never flickers.
    private func pollHover() {
        guard let store, panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let inside = hoverZone.contains(mouse)
        // Captured before `lastInside` is updated below, or the edge is always false.
        let justEntered = inside && lastInside != true
        if inside != lastInside {
            lastInside = inside
            probe("hover", extra: ["inside": inside,
                                   "mouseX": mouse.x, "mouseY": mouse.y])
            if RailWindow.debugHover {
                print("[Perch] hover=\(inside) mouse=\(Int(mouse.x)),\(Int(mouse.y)) "
                    + "panel=\(rectDesc(panel.frame)) zone=\(rectDesc(hoverZone)) "
                    + "screen=\(rectDesc(pinnedScreen.visibleFrame))")
                fflush(stdout)
            }
        }
        // "Hide until I reach for it": the island is invisible while nothing needs
        // the user, and reaching the edge brings it back. Reveal is immediate —
        // anything slower feels broken, because the user is already looking at the
        // spot — but EXPANDING waits for a short dwell, or brushing past the edge on
        // the way to a scrollbar would throw the whole roster open.
        let revealed = updateHiddenState(inside: inside, store: store)

        if inside {
            // WHILE the user is looking, not only as they arrive. Switching TABS inside
            // an already-frontmost terminal fires no activation notification at all, so
            // an enter-edge-only refresh left the marker on the previous session until
            // the cursor left and came back — the owner saw it as the underline lagging.
            // Only ever while hovering, so this still costs nothing at rest.
            focus.refreshIfStale(maxAge: justEntered ? 0 : RailWindow.hoverFocusFreshness)
            syncFocusedSlot()
        }
        if inside || store.islandPinned || interaction.state.isPinned {
            collapseAt = nil
            if inside, revealed { interaction.hoverEntered() }
            syncExpansion()
        } else if store.islandExpanded {
            if collapseAt == nil { collapseAt = Date().addingTimeInterval(0.25) }
            if let d = collapseAt, Date() >= d {
                collapseAt = nil
                interaction.hoverLeft()
                syncExpansion()
            }
        } else {
            collapseAt = nil
        }

        // The panel is permanently expanded-sized, so up to 236pt of it is
        // transparent nothing sitting over the desktop. Let clicks through it
        // unless the cursor is actually over the drawn island, or the island would
        // silently swallow every click in a wide strip down the screen edge.
        let target = slotUnderCursor(mouse)
        if store.hoveredSlotID != target { store.hoveredSlotID = target }
        let overIsland = islandRect.insetBy(dx: -2, dy: -2).contains(mouse)
        if panel.ignoresMouseEvents == overIsland {
            panel.ignoresMouseEvents = !overIsland
        }
    }

    /// Joins the focused terminal to a slot. Ambiguity clears the marker rather than
    /// guessing — see FocusPresence.focusedSlot.
    private func syncFocusedSlot() {
        guard let store else { return }
        let id = FocusPresence.focusedSlot(tty: focus.focusedTTY,
                                           nativeID: focus.focusedNativeID,
                                           slots: store.slots)
        if store.focusedSlotID != id { store.focusedSlotID = id }
    }

    /// Stops or restarts the two things that only matter while somebody can see the
    /// screen: the 15Hz hover poll and the face.
    ///
    /// Idempotent, and safe to call before either exists.
    private func setUIPolling(_ on: Bool) {
        guard on else {
            hoverTimer?.invalidate()
            hoverTimer = nil
            eyes.stop()
            focus.setPolling(false)
            return
        }
        if hoverTimer == nil {
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0,
                                              repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.pollHover() }
            }
        }
        focus.setPolling(true)
        syncEyes()
    }

    /// Idempotent: `EyeModel.start()` already guards against double-starting, and
    /// stop() is safe when nothing is running.
    private func syncEyes() {
        if Prefs.shared.showEyes {
            eyes.start()
        } else {
            eyes.stop()
        }
    }

    private func relayout() {
        guard let store else { return }
        let screen = pinnedScreen
        // .welcome keeps the island visible even on an empty rail — otherwise a
        // first-run greeting would vanish the moment it appeared.
        let anyVisible = !history.entries.isEmpty || store.slots.contains { $0.file != nil }
            || interaction.state == .welcome
        if !anyVisible {
            collapseAt = nil
            interaction.collapse()
            syncExpansion()
            if panel.isVisible { panel.orderOut(nil) }   // the island vanishes entirely
            return
        }
        // THE PANEL NEVER CHANGES SIZE ON HOVER. It is always big enough for the
        // expanded state; only the island inside it animates.
        //
        // This is not an optimisation, it is the only correct option. When the
        // panel resized, NSHostingView's coordinate space shifted 224pt and
        // SwiftUI animated the island's geometry in LOCAL coordinates — local
        // x=48 -> x=272 — with no idea the window had moved the opposite way. On
        // screen that read as the island starting a fifth of the way inboard and
        // sliding right to meet the bezel: "the border gets pulled off the bezel
        // and snaps back". No anchor or alignment fixes it, because the bug is
        // that the reference frame itself moved mid-animation. A static panel has
        // one fixed coordinate space, so the island's right edge is welded to the
        // bezel at every instant, by construction. tools/perch-bezel measures it
        // optically; the analytic checks cannot see inside SwiftUI's layout.
        let expanded = store.islandExpanded
        // ONE geometry funnel. Every number below is arithmetic over the pinned
        // screen's visibleFrame and the fleet count, and it all lives in
        // IslandLayout (Geometry.swift) so it can be asserted headlessly. The
        // panel is sized for the EXPANDED state regardless of hover, so its size
        // depends only on the fleet — never on hover. The island's top-right
        // corner, (visible.maxX, anchorTop), is the fixed point of the layout and
        // is identical in both states.
        let layout = currentLayout(screen: screen)
        let frame = layout.panelFrame
        // Tell the view the resolved height BEFORE the frame work, so the island and
        // its window are sized from one number in one pass. Guarded on change: this
        // is @Published and relayout() runs on every slots/history tick.
        if geometry.layout != layout { geometry.layout = layout }
        // The DRAWN island, per state — not the panel. The panel carries up to
        // 236pt of transparent slack, so asserting on it would hide a drifting
        // island entirely.
        collapsedRect = layout.collapsedRect
        expandedRect = layout.expandedRect
        // IDEMPOTENT: one funnel computes the desired state and applies it
        // atomically. The desired frame is now a pure function of the fleet.
        let onScreen = panel.isVisible
        let frameChanged = !(onScreen && Self.sameFrame(panel.frame, frame))
        if frameChanged {
            panel.setFrame(frame, display: onScreen)
            if RailWindow.debugHover {
                print("[Perch] relayout expanded=\(expanded) want=\(rectDesc(frame)) "
                    + "got=\(rectDesc(panel.frame))")
                fflush(stdout)
            }
            if !onScreen {
                // Not unconditionally 1: with hide-until-hovered on, a relayout
                // while the island is hidden would flash it onto the screen.
                panel.alphaValue = Prefs.shared.hideUntilHover ? panel.alphaValue : 1
                panel.orderFrontRegardless()
            }
        }
        // Probe unconditionally, AFTER the frame work. Now that the panel size no
        // longer depends on hover, expanding leaves the frame untouched — and when
        // this record was emitted only on a frame change, the expansion became
        // invisible to the checker ("0 expanded layouts") even though it happened.
        // What is asserted has to be the island, not the window.
        probe("relayout", extra: ["wantX": frame.minX, "wantY": frame.minY,
                                  "wantW": frame.width, "wantH": frame.height,
                                  "frameChanged": frameChanged])
    }

    /// Collapsed island height: the eye row plus the fixed-position tile stack.
    static func collapsedHeight(slotCount n: Int) -> CGFloat {
        IslandMetrics.collapsedHeight(slotCount: n)
    }

    /// Transparent slack around the island inside its panel.
    ///
    /// A window clips its content, so ANY transform that moves pixels outside the
    /// island's own bounds gets sliced (the 1.08 queue-clear stretch chopped its
    /// ends). The panel is therefore bigger than the island.
    ///
    /// The slack is ASYMMETRIC and `top` is a CONSTANT, which is load-bearing: the
    /// island is pinned by its top-right corner at (panel.maxX, panel.maxY - top),
    /// and that point must be identical in both states. When the slack was
    /// symmetric and proportional to height, the corner moved between states, so
    /// during the expansion the island's right edge visibly pulled off the bezel
    /// and snapped back — it was being POSITIONED by centre alignment from an
    /// animating size instead of anchored. Growth must be leftward and downward
    /// from a fixed corner, so all the give lives on the left and the bottom.
    static let slackLeft = IslandMetrics.slackLeft
    static let slackTop = IslandMetrics.slackTop
    static func slackBottom(islandHeight: CGFloat) -> CGFloat {
        IslandMetrics.slackBottom(islandHeight: islandHeight)
    }

    /// Single source of truth for island height - used by BOTH the panel and
    /// the SwiftUI view, so they can never disagree. (The fittingSize
    /// experiment did disagree; never again.)
    ///
    /// EXPANSION NEVER SHRINKS THE ISLAND. Signal rows are more compact than a
    /// tile per agent, so from 3 agents up the raw expanded height comes out
    /// SHORTER than the collapsed one (5 agents: 186 -> 106). With the top edge
    /// pinned, those pixels vanished off the bottom, out from under the very
    /// cursor that triggered the expansion - which un-hovered it, collapsed it,
    /// re-hovered it, at 4Hz. That was the "it jumps to the middle of the
    /// screen" bug. The floor below is load-bearing, not cosmetic.
    static func panelHeight(slotCount n: Int, signalCount: Int, expanded: Bool) -> CGFloat {
        IslandMetrics.panelHeight(slotCount: n, signalCount: signalCount, expanded: expanded)
    }

    private func syncExpansion() {
        guard let store else { return }
        let expanded = interaction.state != .collapsed
        if store.islandExpanded != expanded { store.islandExpanded = expanded }
    }

    // Open/resume run AppleScript and subprocesses that can block for seconds —
    // a first-run Automation consent dialog or a busy Terminal would freeze the
    // island (hover poll, retirement, everything) if they ran on the main thread
    // (H-APP-2). Compute off-main; outcomes are reported back on main, and the user
    // hears an immediate "opening…" so the click never feels ignored.
    private var focusInFlight = false

    private func open(_ slot: Slot) {
        guard let file = slot.file, !focusInFlight else { return }
        focusInFlight = true
        let project = SessionPresentation.projectName(project: file.project, cwd: file.cwd)
        store?.report(focus: "Opening \(project)…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FocusEngine.focus(handle: file.handle, cwd: file.cwd, project: project,
                                           sessionID: file.session, agent: file.agent)
            let permissionError = FocusEngine.lastPermissionError
            FocusEngine.lastPermissionError = nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.focusInFlight = false
                self.store?.report(focus: permissionError ?? result.message)
                if result.succeeded {
                    self.interaction.collapse()
                    self.syncExpansion()
                }
            }
        }
    }

    private func resume(_ session: HistoricalSession) {
        guard !focusInFlight else { return }
        focusInFlight = true
        store?.report(focus: "Resuming \(session.title)…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ResumeEngine.resume(session)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.focusInFlight = false
                self.store?.report(focus: result.message)
                if result.succeeded {
                    self.history.markOpened(session.id)
                    self.interaction.collapse()
                    self.syncExpansion()
                }
            }
        }
    }

    private var railRecords: [SessionRecord] {
        guard let store else { return [] }
        return history.railRecords(liveSlots: store.slots, now: store.now)
    }

    /// See All swaps in a larger fixed surface than the hover overview.
    private var isLibrarySurface: Bool {
        if case .library = interaction.state { return true }
        return false
    }

    /// The placement actually used: the user's choice unless the Dock has taken that
    /// edge since they chose it (they can move the Dock at any time, and Perch must
    /// not end up underneath it). Falling back is silent on purpose — an alert from a
    /// bezel widget about a Dock move would be worse than the fallback.
    private var resolvedEdge: IslandEdge {
        // Verification only, and it says so: the Dock rule exists to stop a real
        // collision, but the checker has to be able to photograph an edge the
        // developer's own Dock happens to occupy — otherwise the only edges that ever
        // get looked at are the ones this machine allows.
        if let forced = ProcessInfo.processInfo.environment["PERCH_FORCE_EDGE"],
           let edge = IslandEdge(rawValue: forced) {
            return edge
        }
        let wanted = Prefs.shared.placement
        if DockPresence.isAvailable(wanted, screen: pinnedScreen) { return wanted }
        return DockPresence.availableEdges(screen: pinnedScreen).first ?? .right
    }

    /// Which surface the navigation state is showing. Rename is a mode of the card,
    /// not a surface of its own, so it sizes like one.
    private var currentSurface: IslandSurface {
        switch interaction.state {
        case .welcome: return .welcome
        case .settings: return .settings
        case .library: return .library
        case .pinnedDetail, .rename, .libraryDetail, .libraryRename: return .detail
        case .collapsed, .transientOverview, .pinnedOverview: return .overview
        }
    }

    /// How tall the CURRENT surface's content really is, measured at the width the
    /// island gives it. nil for surfaces whose height is not content-driven (the
    /// hover overview stays fleet-only, and the library's list is unbounded).
    private func currentContentHeight() -> CGFloat? {
        switch interaction.state {
        case .welcome:
            return SurfaceMeasure.welcomeIslandHeight()
        case .settings:
            return SurfaceMeasure.settingsIslandHeight()
        case let .pinnedDetail(id), let .rename(id),
             let .libraryDetail(id), let .libraryRename(id):
            guard let store,
                  let record = history.allRecords(liveSlots: store.slots)
                      .first(where: { $0.id == id })
            else { return nil }
            let renaming: Bool
            switch interaction.state {
            case .rename, .libraryRename: renaming = true
            default: renaming = false
            }
            return SurfaceMeasure.detailIslandHeight(.init(
                slot: record.slot,
                nativeTitle: record.history.title,
                now: store.now,
                isRenaming: renaming,
                historicalClosed: !record.isLive,
                resumable: record.isResumable,
                pinnedSession: record.pinned,
                actionMessage: store.focusMessage))
        case .collapsed, .transientOverview, .pinnedOverview, .library:
            return nil
        }
    }

    /// The live inputs to the pure layout — the pinned screen, the fleet, which
    /// surface is showing, and (for explicit surfaces) how tall its content measured.
    /// Everything past this point is arithmetic, which is the whole reason it lives
    /// in Geometry.swift instead of here.
    private func currentLayout(screen: NSScreen? = nil) -> IslandLayout {
        IslandLayout(visible: (screen ?? pinnedScreen).visibleFrame,
                     slotCount: railRecords.count,
                     signalCount: store?.attentionQueue.count ?? 0,
                     surface: currentSurface,
                     contentHeight: currentContentHeight(),
                     showEyes: Prefs.shared.showEyes,
                     edge: resolvedEdge,
                     notch: NotchGeometry.notch(of: screen ?? pinnedScreen),
                     full: (screen ?? pinnedScreen).frame)
    }

    private var currentExpandedWidth: CGFloat { currentLayout().expandedWidth }

    private var currentExpandedHeight: CGFloat { currentLayout().expandedHeight }
}

/// MacBook-notch silhouette: convex tip corners at the notch's own radius, and
/// slight concave fillets where the top/bottom walls melt into the bezel edge.
struct IslandShape: Shape {
    var tipRadius: CGFloat = 8    // ~ MacBook notch corner
    var fillet: CGFloat = 5       // subtle weld where walls rise into the bezel
    /// Which edge the flat, welded side faces.
    ///
    /// The silhouette is authored ONCE, for the right edge, and transformed — not
    /// re-authored per edge. Every curve in it is a scar (see the notes in
    /// RailWindow): a second hand-written path would drift from this one the first
    /// time either was touched, and the drift would be invisible until someone
    /// switched placement.
    var edge: IslandEdge = .right

    func path(in rect: CGRect) -> Path {
        let base = edge.isVertical ? rect
            : CGRect(x: 0, y: 0, width: rect.height, height: rect.width)
        let path = rightEdgePath(in: base)
        switch edge {
        case .right:
            return path
        case .left:
            // Mirror across x: the weld moves to x = 0.
            return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1,
                                                   tx: base.width, ty: 0))
        case .top:
            // Rotate so the welded side lands on y = 0, keeping the outer tip corners
            // on the far side. (x, y) -> (y, baseWidth - x).
            return path.applying(CGAffineTransform(a: 0, b: -1, c: 1, d: 0,
                                                   tx: 0, ty: base.width))
        case .bottom:
            // (x, y) -> (baseHeight - y, x): welded side lands on y = rect.height.
            return path.applying(CGAffineTransform(a: 0, b: 1, c: -1, d: 0,
                                                   tx: base.height, ty: 0))
        }
    }

    private func rightEdgePath(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = min(tipRadius, w / 2)
        let f = min(fillet, h / 2)
        var p = Path()
        p.move(to: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - f, y: f),
                       control: CGPoint(x: w, y: f))
        p.addLine(to: CGPoint(x: r, y: f))
        p.addQuadCurve(to: CGPoint(x: 0, y: f + r),
                       control: CGPoint(x: 0, y: f))
        p.addLine(to: CGPoint(x: 0, y: h - f - r))
        p.addQuadCurve(to: CGPoint(x: r, y: h - f),
                       control: CGPoint(x: 0, y: h - f))
        p.addLine(to: CGPoint(x: w - f, y: h - f))
        p.addQuadCurve(to: CGPoint(x: w, y: h),
                       control: CGPoint(x: w, y: h - f))
        p.closeSubpath()
        return p
    }
}

// MARK: - The island panel

/// Mouse events the SwiftUI content does not consume bubble up to the window, which is
/// where right-clicks are handled.
///
/// The first attempt put a transparent NSView over every tile, but that view had to
/// return nil from `hitTest` so left-clicks and hover could reach the SwiftUI content
/// underneath — and a view that is invisible to hit-testing never receives the
/// right-click either. Handling it at the panel and resolving the target with
/// `slotUnderCursor` reuses the geometry that already drives hover, and needs no
/// overlay at all.
/// The island acts on the FIRST click, not the second.
///
/// AppKit's default is `acceptsFirstMouse == false`: a click on a window that is not
/// active is spent activating that window and never reaches the view. Perch's panel
/// is a `.nonactivatingPanel` that deliberately never becomes active, so "spent
/// activating" means "spent on nothing" — the first click on a cube, an overview row,
/// or See all was swallowed and the user had to click twice. It presented as "clicking
/// a cube does nothing", which is how the owner reported it.
///
/// Measured before the fix, on a freshly launched app: click 1 produced no tap
/// gesture at all, click 2 opened the card. `tools/perch-check`'s `first-click`
/// scenario now asserts one click is enough.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @MainActor required init(rootView: Content) { super.init(rootView: rootView) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used: the island is built in code") }
}

final class IslandPanel: NSPanel {
    enum EventKind { case rightClick, leftClick }

    var onEvent: ((EventKind, NSPoint) -> Void)?
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func rightMouseDown(with event: NSEvent) {
        onEvent?(.rightClick, NSEvent.mouseLocation)
    }

    override func mouseDown(with event: NSEvent) {
        onEvent?(.leftClick, NSEvent.mouseLocation)
        super.mouseDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
