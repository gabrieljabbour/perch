import SwiftUI

/// Pinned session detail for the unified Perch surface.
///
/// The view owns only temporary rename text. Navigation, persistence, focus,
/// snooze, and dismissal stay with the caller so this cannot create a second
/// path for any session action.
struct UnifiedDetailView: View {
    let slot: Slot
    let nativeTitle: String?
    let now: Date
    let isRenaming: Bool
    let historicalClosed: Bool
    let resumable: Bool
    let pinnedSession: Bool
    let actionMessage: String?
    let onBack: () -> Void
    let onCollapse: () -> Void
    let onBeginRename: () -> Void
    let onCancelRename: () -> Void
    /// Returns false if persistence rejected the otherwise-valid alias.
    let onSaveRename: (String) -> Bool
    let onOpen: () -> Void
    let onTogglePin: () -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var prefs = Prefs.shared
    @State private var renameDraft = ""
    @State private var renameError: String?
    @FocusState private var renameFieldFocused: Bool

    var body: some View {
        Group {
            if isRenaming {
                renameView
            } else {
                detailView
            }
        }
        .frame(width: 252, alignment: .topLeading)
        .onExitCommand {
            if isRenaming { onCancelRename() } else { onCollapse() }
        }
        .onChange(of: isRenaming, initial: true) { _, active in
            guard active else {
                renameError = nil
                renameFieldFocused = false
                return
            }
            renameDraft = displayName
            renameError = nil
            // Focuses only inside an already-active surface. Panel activation
            // remains the responsibility of the integration layer.
            renameFieldFocused = true
        }
    }

    private var detailView: some View {
        VStack(alignment: .leading, spacing: 12) {
            navigationHeader(backAction: onBack, backLabel: "Back to all sessions")

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(displayName)
                        .font(.system(size: 18, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    HStack(spacing: 9) {
                        Button(pinnedSession ? "Pinned" : "Pin to top", action: onTogglePin)
                            .foregroundStyle(pinnedSession
                                ? Color(red: 0.70, green: 0.62, blue: 1.0) : .secondary)
                        Button("Rename", action: onBeginRename)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                }

                HStack(spacing: 5) {
                    Text(agentName)
                        .fontWeight(.medium)
                    Text("·")
                    Text(location)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: statusSymbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .frame(width: 13)
                    Text(statusLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(statusColor)
                    Spacer(minLength: 4)
                    Text(updatedText)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }

                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            }

            if let actionMessage {
                Text(actionMessage)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 7) {
                Button(historicalClosed ? historicalActionTitle : "Open session", action: onOpen)
                    .buttonStyle(UnifiedPrimaryButtonStyle())
                    .disabled(historicalClosed && !resumable)
                    .opacity(historicalClosed && !resumable ? 0.42 : 1)

                if historicalClosed {
                    Text(resumable
                         ? historicalResumeHint
                         : "The local transcript is no longer available.")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isActionable {
                    HStack(spacing: 7) {
                        Button("Snooze 15m", action: onSnooze)
                            .buttonStyle(UnifiedSecondaryButtonStyle())
                        Button("Dismiss", action: onDismiss)
                            .buttonStyle(UnifiedSecondaryButtonStyle())
                    }
                }
            }
        }
    }

    private var historicalActionTitle: String {
        file?.agent == "claude-desktop" ? "Open Claude Desktop" : "Resume session"
    }

    private var historicalResumeHint: String {
        if file?.agent == "claude-desktop" {
            return "Claude does not expose an exact local link; Perch opens the app and names the conversation."
        }
        if file?.agent == "codex" {
            return "This reopens the exact saved conversation."
        }
        return "This opens the exact saved conversation in Terminal."
    }

    private var renameView: some View {
        VStack(alignment: .leading, spacing: 14) {
            navigationHeader(backAction: onCancelRename, backLabel: "Cancel renaming")

            VStack(alignment: .leading, spacing: 3) {
                Text("Rename session")
                    .font(.system(size: 18, weight: .semibold))
                Text("Use a short, memorable title")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Session title")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Session name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(renameError == nil ? Color.white.opacity(0.14) : Palette.vermillion,
                                    lineWidth: renameError == nil ? 0.5 : 1)
                    }
                    .focused($renameFieldFocused)
                    .onSubmit(saveRename)
                    .onChange(of: renameDraft) { _, _ in
                        if renameError != nil { renameError = validationMessage }
                    }

                HStack(alignment: .firstTextBaseline) {
                    Text(renameError ?? "48 characters maximum")
                        .foregroundStyle(renameError == nil ? Color.secondary : Palette.vermillion)
                    Spacer(minLength: 6)
                    Text("\(renameDraft.count)/48")
                        .foregroundStyle(renameDraft.count > 48
                            ? Palette.vermillion
                            : Color.white.opacity(0.35))
                        .monospacedDigit()
                }
                .font(.system(size: 9))
            }

            VStack(spacing: 7) {
                Button("Save name", action: saveRename)
                    .buttonStyle(UnifiedPrimaryButtonStyle())
                Button("Cancel", action: onCancelRename)
                    .buttonStyle(UnifiedSecondaryButtonStyle())
            }
        }
    }

    private func navigationHeader(backAction: @escaping () -> Void, backLabel: String) -> some View {
        HStack {
            Button(action: backAction) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(backLabel)

            Spacer()

            Button(action: onCollapse) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Collapse Perch")
        }
        .frame(height: 24)
    }

    private var file: SessionFile? { slot.file }
    private var displayState: SessionDisplayState {
        SessionPresentation.displayState(for: slot, now: now)
    }
    private var statusLabel: String {
        historicalClosed ? (resumable ? "Closed · resumable" : "History unavailable")
            : displayState.statusLabel
    }

    private var projectName: String {
        SessionPresentation.projectName(project: file?.project ?? "", cwd: file?.cwd ?? "")
    }

    private var displayName: String {
        guard let file else { return projectName }
        return prefs.alias(for: file) ?? nativeTitle ?? projectName
    }

    private var agentName: String {
        SessionPresentation.agentName(file?.agent ?? "unknown")
    }

    private var location: String {
        SessionPresentation.compactPath(file?.cwd ?? "")
    }

    private var summary: String {
        guard let file else { return "Session ended" }
        return SessionPresentation.summary(file.summary, event: file.event)
    }

    private var isActionable: Bool {
        displayState.needsHuman && !slot.dismissed
    }

    private var updatedText: String {
        guard let timestamp = file.flatMap({ ISODate.parse($0.ts) }) else { return "update unknown" }
        let seconds = max(0, now.timeIntervalSince(timestamp))
        if seconds < 10 { return "now" }
        if seconds < 60 { return "\(Int(seconds))s ago" }
        if seconds < 3_600 { return "\(Int(seconds / 60))m ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3_600))h ago" }
        return "\(Int(seconds / 86_400))d ago"
    }

    private var statusColor: Color {
        switch displayState {
        case .starting: return .purple
        case .working(let stale): return Palette.working.opacity(stale ? 0.65 : 1)
        case .ready: return .gray
        case .needsApproval: return Palette.confirm
        case .needsAnswer: return Palette.question
        case .blocked, .failed: return Palette.vermillion
        case .done: return .green
        case .ended: return .gray.opacity(0.5)
        }
    }

    private var statusSymbol: String {
        switch displayState {
        case .starting: return "sparkle"
        case .working: return "bolt.fill"
        case .ready: return "moon.zzz.fill"
        case .needsApproval: return "checkmark.circle.fill"
        case .needsAnswer: return "questionmark"
        case .blocked: return "hand.raised.fill"
        case .done: return "checkmark"
        case .failed: return "xmark"
        case .ended: return "minus"
        }
    }

    private var validationMessage: String? {
        let candidate = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.isEmpty { return "Enter a title." }
        if candidate.count > 48 { return "Use 48 characters or fewer." }
        return nil
    }

    private func saveRename() {
        guard validationMessage == nil,
              let alias = Prefs.validatedAlias(renameDraft) else {
            renameError = validationMessage ?? "Enter a valid title."
            return
        }
        guard onSaveRename(alias) else {
            renameError = "This session could not save a name."
            return
        }
        renameError = nil
    }
}

private struct UnifiedPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.88))
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(Color.white.opacity(configuration.isPressed ? 0.76 : 0.92),
                        in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct UnifiedSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.white.opacity(configuration.isPressed ? 0.58 : 0.82))
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(Color.white.opacity(configuration.isPressed ? 0.11 : 0.065),
                        in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            }
    }
}
