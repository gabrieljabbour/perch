import AppKit
import SwiftUI

/// Preferences, inside the island rather than in a separate window.
///
/// Perch has no Dock icon, no menu bar item and no app menu, so a conventional
/// Preferences window would have no way in and no way back. Settings is therefore
/// the same kind of surface as the greeting: explicit (reached by right-clicking the
/// rail), pinned so hover cannot dismiss it mid-change, and sized to its own
/// measured content.
///
/// Every control here changes something the user can SEE the moment they toggle it,
/// so there is no Apply button and no confirmation — `Prefs` writes through
/// immediately and `RailWindow` relays out. A setting that needed applying would be
/// a setting the user could not evaluate.
struct SettingsView: View {
    let onDismiss: () -> Void
    let onShowTour: () -> Void

    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 14) {
                toggle(SettingsCopy.eyesTitle, SettingsCopy.eyesDetail,
                       isOn: prefs.showEyes) { prefs.setShowEyes($0) }

                placementPicker

                appearancePicker

                toggle(SettingsCopy.hideTitle, SettingsCopy.hideDetail,
                       isOn: prefs.hideUntilHover) { prefs.setHideUntilHover($0) }
            }
            .padding(.top, 10)

            Spacer(minLength: 0)
            // Quit sits apart from Done, above it and quieter, because they are not
            // the same kind of action and a mis-click costs the user the whole app.
            VStack(alignment: .leading, spacing: 4) {
                Button(SettingsCopy.quit) { Quit.perform() }
                    .buttonStyle(UnifiedSecondaryButtonStyle())
                Text(SettingsCopy.quitDetail)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 14)

            HStack(spacing: 8) {
                Button(SettingsCopy.tour, action: onShowTour)
                    .buttonStyle(UnifiedSecondaryButtonStyle())
                Button(SettingsCopy.done, action: onDismiss)
                    .buttonStyle(UnifiedPrimaryButtonStyle())
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 6)
        // The silhouette ends in a rounded tip; nothing may ride the wall. Same
        // reason WelcomeView carries a bottom inset.
        .padding(.bottom, 22)
        .onExitCommand(perform: onDismiss)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(SettingsCopy.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close settings")
        }
        .frame(height: 18)
    }

    /// One row: a name, a sentence saying what it does, and the switch. The sentence
    /// is not decoration — "Eyes" alone does not tell you that turning them off also
    /// shortens the rail.
    private func toggle(_ title: String, _ detail: String, isOn: Bool,
                        set: @escaping (Bool) -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(get: { isOn }, set: set))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel(title)
        }
    }

    /// Placement, with the Dock's edge visibly unavailable rather than missing.
    ///
    /// Showing it greyed with the reason attached answers the question the user would
    /// otherwise ask ("why can't I put it on the left?"); silently dropping the option
    /// looks like a bug in Perch rather than a consequence of where their Dock is.
    private var placementPicker: some View {
        let available = DockPresence.availableEdges(screen: NSScreen.main)
        let blocked = DockPresence.dockEdge(screen: NSScreen.main)
        return VStack(alignment: .leading, spacing: 4) {
            Text(SettingsCopy.placementTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.9))
            Text(blocked.map(SettingsCopy.placementDetail(dockEdge:))
                    ?? SettingsCopy.placementDetailNoDock)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(IslandEdge.allCases, id: \.self) { option in
                    let usable = available.contains(option)
                    Button(option.label) { prefs.setPlacement(option) }
                        .buttonStyle(SegmentButtonStyle(selected: prefs.placement == option))
                        .disabled(!usable)
                        .opacity(usable ? 1 : 0.35)
                        .help(usable ? "" : SettingsCopy.dockOccupies)
                }
            }
            .padding(.top, 2)
        }
    }

    private var appearancePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(SettingsCopy.appearanceTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.9))
            Text(SettingsCopy.appearanceDetail)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(Prefs.Appearance.allCases, id: \.self) { option in
                    let selected = prefs.appearance == option
                    Button(SettingsCopy.name(for: option)) {
                        prefs.setAppearance(option)
                    }
                    .buttonStyle(SegmentButtonStyle(selected: selected))
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .padding(.top, 2)
        }
    }
}

/// A two-option segmented control. `Picker(.segmented)` renders in the system accent
/// over its own opaque backing, which fights the island's silhouette in both the
/// solid and glass fills; these are plain buttons in the surface's own palette.
struct SegmentButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: selected ? .semibold : .regular))
            .foregroundStyle(Color.white.opacity(selected ? 0.95 : 0.6))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.white.opacity(selected ? 0.16 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.white.opacity(selected ? 0.28 : 0), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// All settings copy in one place, next to the fit budget that polices it.
enum SettingsCopy {
    static let title = "Settings"

    static let eyesTitle = "Show the eyes"
    static let eyesDetail = "The little face at the top of the rail. Turning it off "
        + "also shortens the rail by that row."

    static let placementTitle = "Where Perch lives"
    static let dockOccupies = "Your Dock is on this edge"
    static func placementDetail(dockEdge: IslandEdge) -> String {
        "Pick a screen edge. \(dockEdge.label) is unavailable — your Dock is there, "
            + "and both would fight for the same strip."
    }
    static let placementDetailNoDock = "Pick a screen edge for the rail."

    static let appearanceTitle = "Appearance"
    static let appearanceDetail = "Solid is the near-black bezel look. Glass lets your "
        + "wallpaper through, frosted."

    static let hideTitle = "Hide until I reach for it"
    static let hideDetail = "Perch stays invisible until your cursor reaches the screen "
        + "edge, then slides out. Waiting cubes still appear."

    static let quit = "Quit Perch"
    /// Says the consequence, because it is not the one people expect: the LaunchAgent
    /// would otherwise restart the app immediately, so quitting unloads it, and Perch
    /// is not packaged yet — there is no icon to click to bring it back.
    static let quitDetail = "Stops Perch until you start it again from the terminal "
        + "(tools/perch-dev run). It will not come back on its own."

    static let tour = "How Perch works"
    static let done = "Done"

    static func name(for appearance: Prefs.Appearance) -> String {
        switch appearance {
        case .solid: return "Solid"
        case .glass: return "Glass"
        }
    }
}
