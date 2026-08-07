import AppKit
import SwiftUI

/// Right-click a tile or a signal row: pick an icon for that session, or triage it.
///
/// A real `NSMenu` rather than SwiftUI's `.contextMenu`, for one reason that matters:
/// an open menu swallows mouse-moved events, and the island's hover is POLLED at 15Hz
/// (stale tracking areas are why — see NOTES). So the island would collapse out from
/// under its own menu. `NSMenuDelegate` gives the open/close callbacks needed to pin
/// it; SwiftUI's context menu gives no such signal.
///
/// It is also the home for every future per-session setting — the app has no settings
/// window and no Dock icon, and right-click is a gesture that cannot fire by accident
/// while hovering.
struct SessionContextMenu: NSViewRepresentable {
    let slot: Slot
    let store: SessionStore

    func makeNSView(context: Context) -> NSView {
        let view = CatcherView()
        view.configure(slot: slot, store: store)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? CatcherView)?.configure(slot: slot, store: store)
    }

    /// Transparent overlay that only claims right-clicks; left-clicks and hover fall
    /// through to the SwiftUI content underneath.
    final class CatcherView: NSView, NSMenuDelegate {
        private var slot: Slot?
        private weak var store: SessionStore?

        func configure(slot: Slot, store: SessionStore) {
            self.slot = slot
            self.store = store
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }   // pass everything through

        override func rightMouseDown(with event: NSEvent) {
            present(event)
        }

        /// ⌃-click is the same gesture on a trackpad.
        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) { present(event) } else { super.mouseDown(with: event) }
        }

        private func present(_ event: NSEvent) {
            guard let slot, let f = slot.file else { return }
            let menu = NSMenu()
            menu.delegate = self

            let header = NSMenuItem(title: f.project.isEmpty ? "session" : f.project,
                                    action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            let icons = NSMenu()
            for (label, symbol) in Prefs.symbols {
                let item = NSMenuItem(title: label, action: #selector(pickSymbol(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = symbol
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
                icons.addItem(item)
            }
            icons.addItem(.separator())
            for e in Prefs.emoji {
                let item = NSMenuItem(title: e, action: #selector(pickEmoji(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = e
                icons.addItem(item)
            }
            icons.addItem(.separator())
            let clear = NSMenuItem(title: "Clear icon", action: #selector(clearIcon), keyEquivalent: "")
            clear.target = self
            icons.addItem(clear)

            let iconsItem = NSMenuItem(title: "Icon", action: nil, keyEquivalent: "")
            iconsItem.submenu = icons
            menu.addItem(iconsItem)

            // The triage verbs are here too, so a waiting session can be handled
            // without waiting for its card. The card keeps them as well: it has to
            // work while the island is collapsed, which is its whole point.
            if f.event == .needsInput {
                menu.addItem(.separator())
                let snooze = NSMenuItem(title: "Snooze 15m", action: #selector(snooze), keyEquivalent: "")
                snooze.target = self
                menu.addItem(snooze)
                let dismiss = NSMenuItem(title: "Dismiss", action: #selector(dismiss), keyEquivalent: "")
                dismiss.target = self
                menu.addItem(dismiss)
            }

            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }

        // MARK: Pinning — the reason this is an NSMenu

        func menuWillOpen(_ menu: NSMenu) { store?.islandPinned = true }

        func menuDidClose(_ menu: NSMenu) {
            // Cleared on the next runloop pass: closing dispatches the chosen action,
            // and unpinning first lets the 15Hz poll collapse the island before the
            // action it is about to run has been handled.
            Task { @MainActor [weak store] in store?.islandPinned = false }
        }

        // MARK: Actions

        @objc private func pickSymbol(_ sender: NSMenuItem) {
            guard let f = slot?.file, let symbol = sender.representedObject as? String else { return }
            Prefs.shared.set(Prefs.Icon(symbol: symbol, emoji: nil), for: f)
        }

        @objc private func pickEmoji(_ sender: NSMenuItem) {
            guard let f = slot?.file, let emoji = sender.representedObject as? String else { return }
            Prefs.shared.set(Prefs.Icon(symbol: nil, emoji: emoji), for: f)
        }

        @objc private func clearIcon() {
            guard let f = slot?.file else { return }
            Prefs.shared.clear(for: f)
        }

        @objc private func snooze() {
            guard let slot else { return }
            store?.snooze(slot.id, seconds: 900)
        }

        @objc private func dismiss() {
            guard let slot else { return }
            store?.dismiss(slot.id)
        }
    }
}
