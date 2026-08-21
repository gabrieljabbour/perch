import AppKit
import SwiftUI

/// Measures how tall a surface's content really is, at the width the island really
/// gives it.
///
/// Why this exists at all: every explicit surface used to be a hand-picked constant
/// (`welcomeHeight`, `libraryHeight`) or — worse — borrowed the OVERVIEW's
/// fleet-derived height (the session card), so its size had nothing to do with its
/// content. On a small fleet or a small screen the bottom simply went missing on the
/// user's machine, and the one test that claimed to check it measured the copy
/// UNWRAPPED: 804pt wide and 242pt tall, against a real column of 258pt and a real
/// height of 379pt. A measurement taken at the wrong width is not a measurement.
///
/// Two rules keep this honest:
///
/// 1. **Measure at the constrained width.** `NSHostingView.fittingSize` on an
///    unconstrained view reports the text's IDEAL single-line width. Everything here
///    goes through `.frame(width:)` first.
/// 2. **Measure the unscrolled content.** A `ScrollView` is flexible, so its
///    `fittingSize` is meaningless. `SurfaceScroll` wraps content at the composition
///    site (`RailView.rows`) and never inside the views this file measures.
@MainActor
enum SurfaceMeasure {
    /// The content column inside the island, derived from the same numbers
    /// `RailView` pads with — leading `padH + 4`, trailing strip + gutter. Read it
    /// from here rather than restating 252/258 anywhere.
    static func contentWidth(islandWidth: CGFloat) -> CGFloat {
        islandWidth
            - (IslandMetrics.padH + 4)
            - (IslandMetrics.collapsedWidth + IslandMetrics.railGutter)
    }

    static var unifiedContentWidth: CGFloat {
        contentWidth(islandWidth: IslandMetrics.expandedWidth)
    }

    /// Natural height of `view` at `width`, expressed as an ISLAND height: the
    /// content sits inside `padV` at top and bottom, and `IslandLayout` wants the
    /// number that includes them.
    static func islandHeight<V: View>(of view: V, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: view.frame(width: width))
        return (host.fittingSize.height + IslandMetrics.padV * 2).rounded(.up)
    }

    // MARK: The greeting

    /// The greeting's envelope is the TALLEST of its pages, not the current one, so
    /// paging through the tour never resizes the island mid-read.
    ///
    /// Cached: the copy is a compile-time constant, so this can only ever produce
    /// one answer per process.
    static func welcomeIslandHeight() -> CGFloat {
        if let cached = cachedWelcomeHeight { return cached }
        let width = unifiedContentWidth
        let tallest = (0..<WelcomeCopy.pageCount)
            .map { islandHeight(of: WelcomeView(onDismiss: {}, startPage: $0), width: width) }
            .max() ?? IslandMetrics.welcomeHeight
        cachedWelcomeHeight = tallest
        return tallest
    }

    private static var cachedWelcomeHeight: CGFloat?

    // MARK: Settings

    /// Settings is measured, not cached: its height depends on the CURRENT values
    /// (the appearance row is taller than a plain toggle row, and detail text wraps
    /// differently per state), and it is opened rarely enough that ~1ms per relayout
    /// is invisible. Caching it by value would be a cache keyed on the thing the user
    /// is actively changing.
    static func settingsIslandHeight() -> CGFloat {
        islandHeight(of: SettingsView(onDismiss: {}, onShowTour: {}),
                     width: unifiedContentWidth)
    }

    // MARK: Session cards

    /// Height of one session card. Keyed by everything the card renders, so a
    /// re-measure happens when the copy changes and never on a mere clock tick.
    static func detailIslandHeight(_ input: DetailInput) -> CGFloat {
        if let cached = detailCache[input.key] { return cached }
        let height = islandHeight(of: input.view(), width: unifiedContentWidth)
        // Small bounded cache: one entry per distinct card the user has opened this
        // session. Dropping it wholesale is fine — the next open re-measures in ~1ms.
        if detailCache.count > 64 { detailCache.removeAll() }
        detailCache[input.key] = height
        return height
    }

    private static var detailCache: [String: CGFloat] = [:]

    /// Everything `UnifiedDetailView` needs in order to lay out — the callbacks are
    /// excluded deliberately, because they cannot affect a single pixel. Building the
    /// measured view from the same struct the live view is built from is what stops
    /// the two drifting apart.
    struct DetailInput {
        let slot: Slot
        let nativeTitle: String?
        let now: Date
        let isRenaming: Bool
        let historicalClosed: Bool
        let resumable: Bool
        let pinnedSession: Bool
        let actionMessage: String?

        /// `now` is excluded: it only feeds the one-line freshness label, and
        /// including it would re-measure on every clock tick.
        @MainActor
        var key: String {
            let file = slot.file
            return [
                slot.id,
                nativeTitle ?? "",
                file?.summary ?? "",
                file?.project ?? "",
                file?.cwd ?? "",
                file?.event.rawValue ?? "",
                file?.attention?.kind.rawValue ?? "",
                file.flatMap { Prefs.shared.alias(for: $0) } ?? "",
                isRenaming ? "1" : "0",
                historicalClosed ? "1" : "0",
                resumable ? "1" : "0",
                pinnedSession ? "1" : "0",
                actionMessage ?? "",
            ].joined(separator: "\u{1F}")
        }

        @MainActor
        func view() -> UnifiedDetailView {
            UnifiedDetailView(
                slot: slot, nativeTitle: nativeTitle, now: now, isRenaming: isRenaming,
                historicalClosed: historicalClosed, resumable: resumable,
                pinnedSession: pinnedSession, actionMessage: actionMessage,
                onBack: {}, onCollapse: {}, onBeginRename: {}, onCancelRename: {},
                onSaveRename: { _ in true }, onOpen: {}, onTogglePin: {},
                onSnooze: {}, onDismiss: {})
        }
    }
}

/// Scrolling is what turns "this screen is too short" into "read the rest" instead
/// of "the bottom is gone".
///
/// Explicit surfaces are sized to their content, but a short display still caps them
/// (`IslandLayout.maxSurfaceHeight`), and content can always outgrow a prediction —
/// a longer summary, a system font change, an accessibility setting the developer's
/// machine does not have. This wrapper is the honest backstop.
///
/// It lives at the composition site rather than inside `WelcomeView`/
/// `UnifiedDetailView` on purpose: `SurfaceMeasure` needs to measure the UNSCROLLED
/// content, and a `ScrollView`'s `fittingSize` would answer with the flexible
/// container's size instead.
struct SurfaceScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content.frame(maxWidth: .infinity, alignment: .topLeading)
        }
        // Only scrolls when it has to, so a card that fits keeps its calm,
        // non-scrollable feel and never rubber-bands under a trackpad flick.
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// A stack whose axis is a value, so one layout serves every placement.
///
/// The strip is the same arrangement — face, then cubes, then whatever did not fit —
/// on all four edges; only the direction changes. Writing it as an `HStack` and a
/// `VStack` side by side would mean two layouts to keep in step, and the one the
/// developer does not use daily would be the one that broke.
struct AxisStack<Content: View>: View {
    let horizontal: Bool
    let spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if horizontal {
            HStack(spacing: spacing) { content }
        } else {
            VStack(spacing: spacing) { content }
        }
    }
}
