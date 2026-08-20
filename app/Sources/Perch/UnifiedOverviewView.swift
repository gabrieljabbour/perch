import SwiftUI

/// Reports the overview roster's scroll offset to `slotUnderCursor`; without it a
/// scrolled roster maps the cursor to the wrong row (stale review assumption: fixed
/// pitch from the top).
private struct OverviewScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Shared cursor-targeting state for the cross-highlight/right-click path.
final class RailScrollState {
    static let shared = RailScrollState()
    var overviewOffset: CGFloat = 0
    private init() {}
}

/// The rail-aligned session roster shown by the unified Perch surface.
///
/// Live rows use the exact 24pt height and 6pt gap of the bezel tiles, in the
/// exact same order. Status lenses only dim unrelated work; they never filter,
/// reorder, or break the one-to-one cube relationship.
struct UnifiedOverviewView: View {
    let rows: [SessionOverviewRow]
    let recentlyClosedRows: [SessionOverviewRow]
    let now: Date
    let pinned: Bool
    let totalRemembered: Int
    let hoveredSessionID: String?
    @Binding var lens: SessionStatusLens
    let onSelect: (Slot) -> Void
    let onShowAll: () -> Void
    let onCollapse: () -> Void

    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(spacing: 0) {
            lensHeader
                .frame(height: RailWindow.eyeH)

            Color.clear.frame(height: RailWindow.eyeGap)

            // M-APP-7: the panel caps its own height (420pt); the roster scrolls
            // inside that budget instead of clipping rows nobody can reach.
            // Alignment with the cubes is exact while the content fits; shorter
            // lists never scroll. Cube-to-row hover uses ids, not screen positions,
            // so it stays correct at any scroll offset.
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: RailWindow.tileGap) {
                    ForEach(rows) { row in
                        if let file = row.slot.file {
                            alignedRow(row, file: file)
                                .frame(height: RailWindow.tileH)
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: OverviewScrollOffsetKey.self,
                                               value: -geo.frame(in: .named("overviewScroll")).minY)
                    }
                )
            }
            .coordinateSpace(name: "overviewScroll")
            .onPreferenceChange(OverviewScrollOffsetKey.self) { RailScrollState.shared.overviewOffset = $0 }
            .scrollBounceBehavior(.basedOnSize)

            if !recentlyClosedRows.isEmpty, rows.count <= 7 {
                recentlyClosed
                    .padding(.top, 9)
            }

            Spacer(minLength: 5)
            seeAllButton
        }
        .frame(width: 252, alignment: .topLeading)
    }

    private var lensHeader: some View {
        HStack(spacing: 3) {
            lensButton(.all, label: "Sessions", count: nil, color: .white.opacity(0.78))
            lensButton(.working, label: "working", count: count(.working), color: Palette.working)
            if count(.needsYou) > 0 {
                lensButton(.needsYou, label: "needs", count: count(.needsYou), color: Palette.confirm)
            }
            if count(.problems) > 0 {
                lensButton(.problems, label: "issue", count: count(.problems), color: Palette.vermillion)
            }

            Spacer(minLength: 1)

            if pinned {
                Button(action: onCollapse) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 16, height: 14)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.48))
                .accessibilityLabel("Collapse Perch")
            }
        }
    }

    private func lensButton(
        _ value: SessionStatusLens,
        label: String,
        count: Int?,
        color: Color
    ) -> some View {
        Button {
            lens = value
        } label: {
            HStack(spacing: 3) {
                if value != .all {
                    Circle().fill(color).frame(width: 4, height: 4)
                }
                Text(count.map { "\($0) \(label)" } ?? label)
                    .lineLimit(1)
            }
            .font(.system(size: 8, weight: value == .all ? .semibold : .medium))
            .foregroundStyle(lens == value ? Color.white.opacity(0.9) : Color.white.opacity(0.43))
            .padding(.horizontal, 4)
            .frame(height: 14)
            .background(Color.white.opacity(lens == value ? 0.075 : 0),
                        in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "\($0) \(label) sessions" } ?? label)
        .accessibilityAddTraits(lens == value ? .isSelected : [])
    }

    private func alignedRow(_ row: SessionOverviewRow, file: SessionFile) -> some View {
        let highlighted = hoveredSessionID == row.id
        let included = lens.matches(row.displayState)
        return Button {
            onSelect(row.slot)
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(displayName(for: file, nativeTitle: row.nativeTitle))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .layoutPriority(2)

                        Text(SessionPresentation.agentName(file.agent))
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.white.opacity(0.34))
                            .lineLimit(1)

                        if row.pinned {
                            Text("◆")
                                .font(.system(size: 6))
                                .foregroundStyle(Color(red: 0.72, green: 0.64, blue: 1.0))
                        }
                    }

                    Text(SessionPresentation.summary(file.summary, event: file.event))
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white.opacity(0.56))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 1) {
                    Text(row.displayState.statusLabel)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(statusColor(row.displayState, file: file))
                        .lineLimit(1)
                    Text(ageText(for: file))
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.32))
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.leading, 5)
            .padding(.trailing, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(highlighted ? 0.075 : 0),
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 6,
                            bottomLeadingRadius: 6,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 0
                        ))
            .contentShape(Rectangle())
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(Color.white.opacity(highlighted ? 0.54 : 0.08))
                    .frame(width: 16, height: 0.5)
                    .offset(x: 16)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .opacity(included ? 1 : 0.22)
        .animation(.easeOut(duration: 0.12), value: included)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(row: row, file: file))
        .help("Show \(displayName(for: file, nativeTitle: row.nativeTitle))")
    }

    private var recentlyClosed: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("RECENTLY CLOSED")
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            }
            .font(.system(size: 8, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(.white.opacity(0.32))

            ForEach(recentlyClosedRows.prefix(2)) { row in
                if let file = row.slot.file {
                    Button { onSelect(row.slot) } label: {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(TileView.color(for: file, now: now))
                                .frame(width: 16, height: 16)
                                .overlay(AgentMarkView(agent: file.agent, size: 8))
                            Text(displayName(for: file, nativeTitle: row.nativeTitle))
                                .font(.system(size: 9, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(ageText(for: file))
                                .font(.system(size: 8).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .frame(height: 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var seeAllButton: some View {
        Button(action: onShowAll) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                Text("See all sessions")
                Spacer()
                Text("\(totalRemembered)").foregroundStyle(.tertiary)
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
    }

    private func count(_ value: SessionStatusLens) -> Int {
        rows.filter { value.matches($0.displayState) }.count
    }

    private func statusColor(_ state: SessionDisplayState, file: SessionFile) -> Color {
        switch state {
        case .starting: return .purple
        case .working(let stale): return Palette.working.opacity(stale ? 0.65 : 1)
        case .ready, .ended: return .gray
        case .needsApproval: return Palette.confirm
        case .needsAnswer: return Palette.question
        case .blocked, .failed: return Palette.vermillion
        case .done: return Color(red: 0.20, green: 0.78, blue: 0.42)
        }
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
        if seconds < 86_400 { return "\(Int(seconds / 3_600))h" }
        return "\(Int(seconds / 86_400))d"
    }

    private func accessibilityLabel(row: SessionOverviewRow, file: SessionFile) -> String {
        let name = displayName(for: file, nativeTitle: row.nativeTitle)
        let agent = SessionPresentation.agentName(file.agent)
        let summary = SessionPresentation.summary(file.summary, event: file.event)
        return "\(name), \(agent), \(row.displayState.statusLabel), \(summary), updated \(ageText(for: file))"
    }
}
