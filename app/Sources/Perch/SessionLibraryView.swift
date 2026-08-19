import SwiftUI

/// The larger, attached history browser. It shares the Perch window and bezel
/// anchor; only the visible island widens while this surface is open.
struct SessionLibraryView: View {
    let records: [SessionRecord]
    let now: Date
    let onSelect: (String) -> Void
    let onBack: () -> Void
    let onCollapse: () -> Void

    @ObservedObject private var prefs = Prefs.shared
    @State private var query = ""
    @State private var expandedSections = Set<String>()

    private let previewCount = 3

    var body: some View {
        VStack(spacing: 10) {
            header
            search
            ScrollView(.vertical) {
                // Rows, not whole date sections, are the lazy units. Keeping
                // every date group inside one VStack eagerly created hundreds
                // of buttons and made trackpad momentum visibly hitch.
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(listItems) { item in
                        switch item {
                        case let .header(title, count, first):
                            sectionHeader(title: title, count: count)
                                .padding(.top, first ? 0 : 11)
                                .padding(.bottom, 3)
                        case let .record(record):
                            row(record)
                        case let .more(section, hidden, expanded):
                            moreButton(section: section, hidden: hidden, expanded: expanded)
                        }
                    }
                    if sections.isEmpty {
                        Text(query.isEmpty ? "No saved sessions yet" : "No sessions match “\(query)”")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 45)
                    }
                }
                .padding(.horizontal, 3)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 452, alignment: .topLeading)
    }

    private var header: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Back to session overview")

            VStack(alignment: .leading, spacing: 1) {
                Text("All Sessions").font(.system(size: 16, weight: .semibold))
                Text("\(records.count) remembered")
                    .font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
            }
            Spacer()
            Button(action: onCollapse) {
                Image(systemName: "xmark").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Collapse Perch")
        }
        .frame(height: 28)
    }

    private var search: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
            TextField("Search sessions", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ record: SessionRecord) -> some View {
        Button { onSelect(record.id) } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(TileView.color(for: record.file, now: now))
                    AgentMarkView(agent: record.file.agent, size: 12)
                }
                .frame(width: 24, height: 24)
                .overlay {
                    if record.pinned {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(red: 0.63, green: 0.51, blue: 1).opacity(0.9), lineWidth: 1.5)
                            .padding(-3)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(name(record)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        Text(SessionPresentation.agentName(record.file.agent))
                            .font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
                        Spacer()
                        Text(age(record.lastUsed)).font(.system(size: 9).monospacedDigit()).foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 6) {
                        Text(record.isLive
                             ? SessionPresentation.displayState(for: record.slot, now: now).statusLabel
                             : (record.isResumable ? "Closed · resumable" : "History unavailable"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(record.isLive ? .secondary : Color.white.opacity(0.48))
                        Text(SessionPresentation.summary(record.file.summary, event: record.file.event))
                            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private struct Section {
        let title: String
        let records: [SessionRecord]
    }

    private enum ListItem: Identifiable {
        case header(title: String, count: Int, first: Bool)
        case record(SessionRecord)
        case more(section: String, hidden: Int, expanded: Bool)

        var id: String {
            switch self {
            case let .header(title, _, _): return "header:\(title)"
            case let .record(record): return "record:\(record.id)"
            case let .more(section, _, _): return "more:\(section)"
            }
        }
    }

    private var listItems: [ListItem] {
        sections.enumerated().flatMap { index, section in
            let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let expanded = expandedSections.contains(section.title) || searching
            let visible = expanded ? section.records : Array(section.records.prefix(previewCount))
            let hidden = section.records.count - visible.count
            var items: [ListItem] = [
                .header(title: section.title, count: section.records.count, first: index == 0)
            ]
            items.append(contentsOf: visible.map(ListItem.record))
            if !searching && section.records.count > previewCount {
                items.append(.more(section: section.title,
                                   hidden: expanded ? section.records.count - previewCount : hidden,
                                   expanded: expanded))
            }
            return items
        }
    }

    private func moreButton(section: String, hidden: Int, expanded: Bool) -> some View {
        Button {
            if expanded { expandedSections.remove(section) }
            else { expandedSections.insert(section) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                Text(expanded ? "Show less" : "See \(hidden) more")
                Spacer()
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.56))
            .padding(.horizontal, 40)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show fewer \(section) sessions" : "See more \(section) sessions")
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(spacing: 7) {
            Text(title.uppercased())
            Text("\(count)")
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
        .font(.system(size: 9, weight: .bold))
        .tracking(0.8)
        .foregroundStyle(.white.opacity(0.4))
    }

    private var sections: [Section] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = records.filter { record in
            needle.isEmpty || [name(record), record.file.project, record.file.cwd,
                               record.history.title ?? "", record.file.summary, record.file.agent]
                .contains { $0.lowercased().contains(needle) }
        }.sorted { $0.lastUsed > $1.lastUsed }

        let calendar = Calendar.current
        var pin: [SessionRecord] = [], today: [SessionRecord] = [], yesterday: [SessionRecord] = []
        var week: [SessionRecord] = [], older: [SessionRecord] = []
        for record in filtered {
            if record.pinned { pin.append(record); continue }
            if calendar.isDateInToday(record.lastUsed) { today.append(record) }
            else if calendar.isDateInYesterday(record.lastUsed) { yesterday.append(record) }
            else if now.timeIntervalSince(record.lastUsed) < 7 * 86400 { week.append(record) }
            else { older.append(record) }
        }
        return [Section(title: "Pinned", records: pin), Section(title: "Today", records: today),
                Section(title: "Yesterday", records: yesterday),
                Section(title: "Previous 7 days", records: week), Section(title: "Older", records: older)]
            .filter { !$0.records.isEmpty }
    }

    private func name(_ record: SessionRecord) -> String {
        prefs.alias(for: record.file)
            ?? record.history.title
            ?? SessionPresentation.projectName(project: record.file.project, cwd: record.file.cwd)
    }

    private func age(_ date: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }
}
