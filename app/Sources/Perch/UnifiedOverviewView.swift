import SwiftUI

/// The grouped session roster shown by the unified Perch surface.
///
/// Its width is fixed to the approved 252pt content column, while height remains
/// entirely parent-owned. The roster scrolls when the parent gives it less room;
/// it never asks `RailWindow` to resize itself.
struct UnifiedOverviewView: View {
    let sections: [SessionOverviewSection]
    let now: Date
    let pinned: Bool
    let totalRemembered: Int
    let onSelect: (Slot) -> Void
    let onShowAll: () -> Void
    let onCollapse: () -> Void

    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(sections) { section in
                        sectionView(section)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)

            Button(action: onShowAll) {
                HStack {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("See all sessions")
                    Spacer()
                    Text("\(totalRemembered)")
                        .foregroundStyle(.tertiary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.78))
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .padding(.top, 6)
        }
        .frame(width: 252, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Sessions")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))

                Text(countSummary)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if pinned {
                Button(action: onCollapse) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.58))
                        .frame(width: 25, height: 25)
                        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Collapse Perch")
                .accessibilityLabel("Collapse Perch")
            }
        }
        .frame(height: 30, alignment: .top)
        .padding(.horizontal, 7)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func sectionView(_ section: SessionOverviewSection) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Text(section.title.uppercased())
                Text("\(section.rows.count)")

                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)
            }
            .font(.system(size: 9, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.white.opacity(0.38))
            .padding(.horizontal, 3)

            VStack(spacing: 0) {
                ForEach(section.rows) { row in
                    if let file = row.slot.file {
                        sessionButton(row: row, file: file)
                    }
                }
            }
        }
    }

    private func sessionButton(row: SessionOverviewRow, file: SessionFile) -> some View {
        Button {
            onSelect(row.slot)
        } label: {
            HStack(spacing: 8) {
                statusGlyph(file: file, slot: row.slot)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(displayName(for: file, nativeTitle: row.nativeTitle))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .layoutPriority(2)

                        Text(SessionPresentation.agentName(file.agent))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.40))
                            .lineLimit(1)

                        Spacer(minLength: 3)

                        Text(ageText(for: file))
                            .font(.system(size: 9).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.38))
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Text(SessionPresentation.summary(file.summary, event: file.event))
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(row: row, file: file))
        .help("Show \(displayName(for: file, nativeTitle: row.nativeTitle))")
    }

    private func statusGlyph(file: SessionFile, slot: Slot) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(TileView.color(for: file))

            AgentMarkView(agent: file.agent, size: 11)

            if [.needsInput, .blocked, .failed].contains(file.event) {
                Image(systemName: TileView.symbol(for: file))
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(2)
                    .background(Color.black.opacity(0.34), in: Circle())
                    .offset(x: 8, y: 8)
            }
        }
        .frame(width: 22, height: 22)
        .opacity(file.event == .ended ? 0.5 : (slot.isStaleWorking ? 0.58 : 1.0))
        .accessibilityHidden(true)
    }

    private var allRows: [SessionOverviewRow] {
        sections.flatMap(\.rows)
    }

    private var countSummary: String {
        let live = allRows.filter { $0.slot.isLive }.count
        let needs = allRows.filter { $0.slot.isLive && $0.displayState.needsHuman }.count
        let problems = allRows.filter {
            $0.slot.isLive && $0.displayState.group == .problem
        }.count

        let liveText = "\(live) live"
        let needsText = needs == 0 ? "nothing needs you" : "\(needs) \(needs == 1 ? "needs" : "need") you"
        let problemText = problems == 0 ? "no problems" : "\(problems) problem\(problems == 1 ? "" : "s")"
        return [liveText, needsText, problemText].joined(separator: " · ")
    }

    private func displayName(for file: SessionFile, nativeTitle: String?) -> String {
        prefs.alias(for: file)
            ?? nativeTitle
            ?? SessionPresentation.projectName(project: file.project, cwd: file.cwd)
    }

    private func ageText(for file: SessionFile) -> String {
        guard let updatedAt = ISODate.parse(file.ts) else { return "—" }
        let seconds = max(0, now.timeIntervalSince(updatedAt))

        if seconds < 60 { return "now" }
        if seconds < 3_600 { return "\(Int(seconds / 60))m" }
        if seconds < 86_400 {
            let hours = Int(seconds / 3_600)
            let minutes = Int(seconds.truncatingRemainder(dividingBy: 3_600) / 60)
            return minutes == 0 ? "\(hours)h" : "\(hours)h\(minutes)m"
        }
        return "\(Int(seconds / 86_400))d"
    }

    private func accessibilityLabel(row: SessionOverviewRow, file: SessionFile) -> String {
        let name = displayName(for: file, nativeTitle: row.nativeTitle)
        let agent = SessionPresentation.agentName(file.agent)
        let summary = SessionPresentation.summary(file.summary, event: file.event)
        return "\(name), \(agent), \(row.displayState.statusLabel), \(summary), updated \(ageText(for: file))"
    }
}
