/// A session row prepared for the unified overview without making any view or
/// layout decisions. Keeping the original slot preserves its stable identity;
/// keeping the derived state lets the eventual view render truthful detail
/// without translating ASE events again.
struct SessionOverviewRow: Identifiable {
    let slot: Slot
    let displayState: SessionDisplayState
    let nativeTitle: String?

    var id: String { slot.id }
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
    static func sections(
        for slots: [Slot],
        pinnedIDs: Set<String> = [],
        recentlyClosedIDs: Set<String> = [],
        nativeTitles: [String: String] = [:]
    ) -> [SessionOverviewSection] {
        var pinned: [SessionOverviewRow] = []
        var needsYou: [SessionOverviewRow] = []
        var problems: [SessionOverviewRow] = []
        var working: [SessionOverviewRow] = []
        var ready: [SessionOverviewRow] = []
        var done: [SessionOverviewRow] = []
        var inactive: [SessionOverviewRow] = []
        var recentlyClosed: [SessionOverviewRow] = []

        for slot in slots {
            // A nil file is a deliberate gap in the bezel, not an overview row.
            guard slot.file != nil else { continue }

            let displayState = SessionPresentation.displayState(for: slot)
            let row = SessionOverviewRow(
                slot: slot,
                displayState: displayState,
                nativeTitle: nativeTitles[slot.id]
            )

            if pinnedIDs.contains(slot.id) {
                pinned.append(row)
                continue
            }
            if recentlyClosedIDs.contains(slot.id) {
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
