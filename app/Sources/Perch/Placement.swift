import AppKit

/// Where the Dock is, and therefore which edges Perch may not use.
///
/// Perch welds itself to a screen edge and reveals itself when the cursor reaches
/// that edge. So does the Dock. Sharing an edge means both of them fighting for the
/// same strip of screen — the Dock pops out over the island, the island's hover zone
/// eats the Dock's, and every click becomes a coin flip. The owner's Dock is on the
/// left, so left is simply not on offer on this machine.
///
/// Two signals, deliberately:
///
/// 1. `com.apple.dock orientation` — the Dock's own answer, and the only one that
///    works when the Dock is set to auto-hide. An auto-hidden Dock still takes the
///    edge the moment the cursor arrives, which is exactly the collision, so
///    "hidden" must NOT read as "that edge is free".
/// 2. The inset between `frame` and `visibleFrame` — what the Dock is actually
///    reserving right now. It cannot see an auto-hidden Dock at all, which is why it
///    is the cross-check and not the source.
///
/// When the two disagree the union wins: an edge is blocked if either says so. This
/// is a case where guessing wrong toward "blocked" costs a placement option, and
/// guessing wrong toward "free" costs a broken app.
@MainActor
enum DockPresence {
    /// The edge the Dock occupies, if it can be determined.
    static func dockEdge(screen: NSScreen? = nil) -> IslandEdge? {
        if let fromDefaults = orientationFromDefaults() { return fromDefaults }
        if let screen, let fromInsets = orientationFromInsets(screen) { return fromInsets }
        // No answer: assume the macOS default rather than declaring every edge free.
        return .bottom
    }

    /// Edges Perch may be placed on, in a stable order for the picker.
    static func availableEdges(screen: NSScreen? = nil) -> [IslandEdge] {
        let blocked = dockEdge(screen: screen)
        return IslandEdge.allCases.filter { $0 != blocked }
    }

    static func isAvailable(_ edge: IslandEdge, screen: NSScreen? = nil) -> Bool {
        availableEdges(screen: screen).contains(edge)
    }

    /// `defaults read com.apple.dock orientation`, read through UserDefaults rather
    /// than by shelling out: the island must never block its own main thread on a
    /// subprocess, and this is consulted on every relayout.
    private static func orientationFromDefaults() -> IslandEdge? {
        guard let dock = UserDefaults(suiteName: "com.apple.dock"),
              let orientation = dock.string(forKey: "orientation")?.lowercased()
        else { return nil }
        switch orientation {
        case "left": return .left
        case "right": return .right
        case "bottom": return .bottom
        default: return nil
        }
    }

    /// What the Dock is reserving on this screen right now. Only trustworthy when
    /// the Dock is NOT auto-hidden, hence the cross-check role.
    private static func orientationFromInsets(_ screen: NSScreen) -> IslandEdge? {
        let f = screen.frame, v = screen.visibleFrame
        let left = v.minX - f.minX
        let right = f.maxX - v.maxX
        let bottom = v.minY - f.minY
        // The menu bar always eats the top, so the top inset says nothing about the
        // Dock and is deliberately not consulted.
        let candidates: [(IslandEdge, CGFloat)] = [(.left, left), (.right, right),
                                                   (.bottom, bottom)]
        guard let biggest = candidates.max(by: { $0.1 < $1.1 }), biggest.1 > 20 else {
            return nil
        }
        return biggest.0
    }
}

/// The notch, as a rect in screen coordinates, or nil on a display without one.
///
/// The top placement is supposed to read as the notch itself growing, so the island
/// has to know where the notch actually is — it is not centred on the visible frame
/// on every Mac, and on an external display there is nothing to merge with.
///
/// `safeAreaInsets.top` is the reliable "is there a notch" signal on macOS 12+.
/// `auxiliaryTopLeftArea`/`auxiliaryTopRightArea` are the menu bar areas either side
/// of it, so the gap between them IS the notch — asking for it this way means we
/// never hard-code a width per machine.
@MainActor
enum NotchGeometry {
    static func notch(of screen: NSScreen) -> CGRect? {
        guard screen.safeAreaInsets.top > 0 else { return nil }
        let f = screen.frame
        let height = screen.safeAreaInsets.top
        guard let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else {
            // A notched display whose auxiliary areas are unavailable: centre a
            // conservative 200pt so the pill still reads as notch-sized.
            return CGRect(x: f.midX - 100, y: f.maxY - height, width: 200, height: height)
        }
        let x = left.maxX
        let width = max(right.minX - left.maxX, 0)
        guard width > 0 else { return nil }
        return CGRect(x: x, y: f.maxY - height, width: width, height: height)
    }
}
