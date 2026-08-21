import AppKit
import SwiftUI

/// Right-click a tile or a signal row: pick an icon for that session, or triage it.
///
/// A real `NSMenu`, for one reason that matters: an open menu swallows mouse-moved
/// events while the island's hover is POLLED at 15Hz (stale tracking areas are why —
/// see NOTES), so the island would collapse out from under its own menu.
/// `NSMenuDelegate` gives the open/close callbacks needed to pin it; SwiftUI's
/// `.contextMenu` gives no such signal.
///
/// Presented BY THE PANEL rather than by a view. The first attempt put a transparent
/// `NSView` over every tile, which had to return nil from `hitTest` so that
/// left-clicks and hover still reached the SwiftUI content underneath — and a view
/// that is invisible to hit-testing never receives the right-click either. So nothing
/// happened, on either button. The target is now resolved from geometry
/// (`RailWindow.slotUnderCursor`), the same way hover already resolves it.
///
/// This menu is also the home for every future per-session setting: the app has no
/// settings window and no Dock icon, and right-click cannot fire by accident while
/// hovering.
@MainActor
enum SessionMenu {
    /// Retained for the lifetime of the menu so the delegate (which owns the pinning)
    /// is not deallocated while it is open.
    private static var liveDelegate: Delegate?

    static func show(for slot: Slot, store: SessionStore, at location: NSPoint, in window: NSWindow) {
        guard let f = slot.file else { return }

        let delegate = Delegate(slot: slot, store: store)
        liveDelegate = delegate

        let menu = NSMenu()
        menu.delegate = delegate

        let header = NSMenuItem(title: f.project.isEmpty ? "session" : f.project,
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let icons = NSMenu()
        for (label, symbol) in Prefs.symbols {
            let item = NSMenuItem(title: label, action: #selector(Delegate.pickSymbol(_:)),
                                  keyEquivalent: "")
            item.target = delegate
            item.representedObject = symbol
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            icons.addItem(item)
        }
        icons.addItem(.separator())
        for e in Prefs.emoji {
            let item = NSMenuItem(title: e, action: #selector(Delegate.pickEmoji(_:)),
                                  keyEquivalent: "")
            item.target = delegate
            item.representedObject = e
            icons.addItem(item)
        }
        icons.addItem(.separator())
        let clear = NSMenuItem(title: "Clear icon", action: #selector(Delegate.clearIcon),
                               keyEquivalent: "")
        clear.target = delegate
        icons.addItem(clear)

        let iconsItem = NSMenuItem(title: "Icon", action: nil, keyEquivalent: "")
        iconsItem.submenu = icons
        menu.addItem(iconsItem)

        // A calm session can leave the rail by hand. Alive-but-calm sessions are not
        // aged off overnight anymore; the rail declutter verb belongs on the tile.
        // Offered on calm tiles only, and hiding is not muting: if the session later
        // asks, blocks, or fails it returns to the rail (SessionHistoryStore
        // .isRailEligible). Hiding a debt is the one thing this verb must not do.
        if !Prefs.shared.isPinned(sessionID: slot.id), [.idle, .done].contains(f.event) {
            menu.addItem(.separator())
            let hide = NSMenuItem(title: "Remove from rail",
                                  action: #selector(Delegate.removeFromRail), keyEquivalent: "")
            hide.target = delegate
            menu.addItem(hide)
        }
        if Prefs.shared.hiddenFromRailCount > 0 {
            let restore = NSMenuItem(
                title: "Restore hidden sessions (\(Prefs.shared.hiddenFromRailCount))",
                action: #selector(Delegate.restoreHidden), keyEquivalent: "")
            restore.target = delegate
            menu.addItem(restore)
        }

        // The triage verbs live here too, so a waiting session can be handled without
        // waiting for its card. The card keeps them as well: it has to work while the
        // island is collapsed, which is its whole point.
        if f.event == .needsInput {
            menu.addItem(.separator())
            let snooze = NSMenuItem(title: "Snooze 15m", action: #selector(Delegate.snooze),
                                    keyEquivalent: "")
            snooze.target = delegate
            menu.addItem(snooze)
            let dismiss = NSMenuItem(title: "Dismiss", action: #selector(Delegate.dismiss),
                                     keyEquivalent: "")
            dismiss.target = delegate
            menu.addItem(dismiss)
        }

        // Screen coords -> the panel's content view, which is what popUp expects.
        let inWindow = window.convertPoint(fromScreen: location)
        let inView = window.contentView?.convert(inWindow, from: nil) ?? inWindow
        menu.popUp(positioning: nil, at: inView, in: window.contentView)
    }

    @MainActor
    final class Delegate: NSObject, NSMenuDelegate {
        private let slot: Slot
        private weak var store: SessionStore?

        init(slot: Slot, store: SessionStore) {
            self.slot = slot
            self.store = store
        }

        func menuWillOpen(_ menu: NSMenu) {
            Task { @MainActor [weak store] in store?.islandPinned = true }
        }

        func menuDidClose(_ menu: NSMenu) {
            // Unpinned on a later runloop pass: closing dispatches the chosen action,
            // and unpinning first would let the 15Hz poll collapse the island before
            // that action has been handled.
            Task { @MainActor [weak store] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                store?.islandPinned = false
            }
        }

        @objc func pickSymbol(_ sender: NSMenuItem) {
            guard let f = slot.file, let symbol = sender.representedObject as? String else { return }
            Prefs.shared.set(Prefs.Icon(symbol: symbol, emoji: nil), for: f)
            store?.report(focus: "icon set for \(f.project)")
        }

        @objc func pickEmoji(_ sender: NSMenuItem) {
            guard let f = slot.file, let emoji = sender.representedObject as? String else { return }
            Prefs.shared.set(Prefs.Icon(symbol: nil, emoji: emoji), for: f)
            store?.report(focus: "icon set for \(f.project)")
        }

        @objc func clearIcon() {
            guard let f = slot.file else { return }
            Prefs.shared.clear(for: f)
            store?.report(focus: "icon cleared for \(f.project)")
        }

        @objc func snooze() { store?.snooze(slot.id, seconds: 900) }
        @objc func dismiss() { store?.dismiss(slot.id) }

        @objc func removeFromRail() {
            Prefs.shared.hideFromRail(slot.id)
            store?.report(focus: "removed from rail — still in See all")
        }

        @objc func restoreHidden() {
            Prefs.shared.restoreAllHiddenFromRail()
            store?.report(focus: "hidden sessions restored")
        }
    }
}

/// Right-click the rail where there is NO cube under the cursor: rail-level
/// verbs (recall the tour, restore hidden sessions).
///
/// Same NSMenuDelegate pin-on-open / deferred-unpin pattern as SessionMenu,
/// deliberately NOT a shared delegate: the session menu's menuDidClose
/// dispatches per-slot actions and restoring that list mid-close would let the
/// 15Hz hover poll collapse the island before this menu's action runs — the
/// exact ordering the deferred unpin exists to prevent has to hold here too.
@MainActor
enum RailMenu {
    /// Retained for the lifetime of the menu so the delegate (which owns the
    /// pinning) is not deallocated while it is open.
    private static var liveDelegate: Delegate?

    static func show(at location: NSPoint, in window: NSWindow,
                     interaction: PerchInteractionCoordinator, store: SessionStore) {
        let delegate = Delegate(interaction: interaction, store: store)
        liveDelegate = delegate

        let menu = NSMenu()
        menu.delegate = delegate

        // Settings first: it is the only way in. Perch has no Dock icon and no menu
        // bar item, so right-clicking the rail is the app's entire front door.
        let settings = NSMenuItem(title: "Settings\u{2026}",
                                  action: #selector(Delegate.showSettings), keyEquivalent: "")
        settings.target = delegate
        menu.addItem(settings)

        let tour = NSMenuItem(title: "How Perch works",
                              action: #selector(Delegate.showTour), keyEquivalent: "")
        tour.target = delegate
        menu.addItem(tour)

        // Quit belongs on the rail menu, not the per-cube menu: it is an APP verb, and
        // a cube's menu is about that session. It also belongs here and not only in
        // Settings, so someone who wants the app gone does not have to go a click
        // deeper to find out how.
        menu.addItem(.separator())
        let quit = NSMenuItem(title: SettingsCopy.quit,
                              action: #selector(Delegate.quitPerch), keyEquivalent: "")
        quit.target = delegate
        quit.toolTip = SettingsCopy.quitDetail
        menu.addItem(quit)

        if Prefs.shared.hiddenFromRailCount > 0 {
            menu.addItem(.separator())
            let restore = NSMenuItem(
                title: "Restore hidden sessions (\(Prefs.shared.hiddenFromRailCount))",
                action: #selector(Delegate.restoreHidden), keyEquivalent: "")
            restore.target = delegate
            menu.addItem(restore)
        }

        // Screen coords -> the panel's content view, which is what popUp expects.
        let inWindow = window.convertPoint(fromScreen: location)
        let inView = window.contentView?.convert(inWindow, from: nil) ?? inWindow
        menu.popUp(positioning: nil, at: inView, in: window.contentView)
    }

    @MainActor
    final class Delegate: NSObject, NSMenuDelegate {
        private let interaction: PerchInteractionCoordinator
        private weak var store: SessionStore?

        init(interaction: PerchInteractionCoordinator, store: SessionStore) {
            self.interaction = interaction
            self.store = store
        }

        func menuWillOpen(_ menu: NSMenu) {
            Task { @MainActor [weak store] in store?.islandPinned = true }
        }

        func menuDidClose(_ menu: NSMenu) {
            // Unpinned on a later runloop pass: closing dispatches the chosen
            // action, and unpinning first would let the 15Hz poll collapse the
            // island before that action has been handled.
            Task { @MainActor [weak store] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                store?.islandPinned = false
            }
        }

        @objc func quitPerch() {
            Quit.perform()
        }

        @objc func showSettings() {
            interaction.showSettings()
        }

        @objc func showTour() {
            interaction.showWelcome()
        }

        @objc func restoreHidden() {
            Prefs.shared.restoreAllHiddenFromRail()
            store?.report(focus: "hidden sessions restored")
        }
    }
}
