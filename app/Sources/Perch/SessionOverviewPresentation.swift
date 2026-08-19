import Foundation

/// A session row prepared for the unified overview without making any view or
/// layout decisions. Keeping the original slot preserves its stable identity;
/// keeping the derived state lets the eventual view render truthful detail
/// without translating ASE events again.
struct SessionOverviewRow: Identifiable {
    let slot: Slot
    let displayState: SessionDisplayState
    let nativeTitle: String?
    let pinned: Bool
    let recentlyClosed: Bool

    var id: String { slot.id }
}

/// A status lens highlights work without moving any row or rail cube. The stable
/// geometry remains the source of identity; the lens only changes emphasis.
enum SessionStatusLens: String, CaseIterable {
    case all, working, needsYou, problems

    func matches(_ state: SessionDisplayState) -> Bool {
        switch self {
        case .all: return true
        case .working: return state.group == .working
        case .needsYou: return state.group == .needsYou
        case .problems: return state.group == .problem
        }
    }
}

/// One non-empty overview bucket. Sections are emitted in product order by
/// `SessionOverviewPresentation`; rows retain their order from the rail slots.
struct SessionOverviewSection: Identifiable {
    let group: SessionDisplayGroup
    let rows: [SessionOverviewRow]

    var id: String { group.title }
    var title: String { group.title }
}

/// Builds the grouped overview from the stable rail slots.
///
/// This is intentionally separate from `SessionStore`: grouping is a
/// presentation concern and must never compact or reorder the bezel itself.
enum SessionOverviewPresentation {
    static func rows(
        for slots: [Slot],
        pinnedIDs: Set<String> = [],
        recentlyClosedIDs: Set<String> = [],
        nativeTitles: [String: String] = [:],
        now: Date = Date()
    ) -> [SessionOverviewRow] {
        slots.compactMap { slot in
            guard slot.file != nil else { return nil }
            return SessionOverviewRow(
                slot: slot,
                displayState: SessionPresentation.displayState(for: slot, now: now),
                nativeTitle: nativeTitles[slot.id],
                pinned: pinnedIDs.contains(slot.id),
                recentlyClosed: recentlyClosedIDs.contains(slot.id)
            )
        }
    }

    static func sections(
        for slots: [Slot],
        pinnedIDs: Set<String> = [],
        recentlyClosedIDs: Set<String> = [],
        nativeTitles: [String: String] = [:],
        now: Date = Date()
    ) -> [SessionOverviewSection] {
        var pinned: [SessionOverviewRow] = []
        var needsYou: [SessionOverviewRow] = []
        var problems: [SessionOverviewRow] = []
        var working: [SessionOverviewRow] = []
        var ready: [SessionOverviewRow] = []
        var done: [SessionOverviewRow] = []
        var inactive: [SessionOverviewRow] = []
        var recentlyClosed: [SessionOverviewRow] = []

        for row in rows(
            for: slots,
            pinnedIDs: pinnedIDs,
            recentlyClosedIDs: recentlyClosedIDs,
            nativeTitles: nativeTitles,
            now: now
        ) {
            let displayState = row.displayState
            if row.pinned {
                pinned.append(row)
                continue
            }
            if row.recentlyClosed {
                recentlyClosed.append(row)
                continue
            }

            switch displayState.group {
            case .pinned, .recentlyClosed:
                inactive.append(row) // overridden above; defensive for future states
            case .needsYou: needsYou.append(row)
            case .problem: problems.append(row)
            case .working: working.append(row)
            case .ready: ready.append(row)
            case .done: done.append(row)
            case .inactive: inactive.append(row)
            }
        }

        return [
            SessionOverviewSection(group: .pinned, rows: pinned),
            SessionOverviewSection(group: .needsYou, rows: needsYou),
            SessionOverviewSection(group: .problem, rows: problems),
            SessionOverviewSection(group: .working, rows: working),
            SessionOverviewSection(group: .ready, rows: ready),
            SessionOverviewSection(group: .done, rows: done),
            SessionOverviewSection(group: .recentlyClosed, rows: recentlyClosed),
            SessionOverviewSection(group: .inactive, rows: inactive),
        ].filter { !$0.rows.isEmpty }
    }
}
