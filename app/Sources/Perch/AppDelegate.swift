import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: SessionStore?
    private var rail: RailWindow?
    private var cards: CardPanelController?
    private var expansionWatcher: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = SessionStore()
        self.store = store

        let cards = CardPanelController(store: store)
        self.cards = cards

        let rail = RailWindow(store: store) { slot in
            // A cube selects a session; the explicit Open Session button performs
            // the focus jump. This keeps inspection calm and prevents an accidental
            // tile click from throwing the user into another terminal window.
            cards.showSpotlight(slot)
        }
        self.rail = rail
        rail.onLayout = { [weak cards] top in
            cards?.anchorTop = top
            cards?.refreshFromStore()
        }
        // Cards live on the same pinned display as the island.
        cards.screenProvider = { [weak rail] in
            rail?.pinnedScreen ?? RailWindow.pickScreen()
        }

        // While the island is expanded (hover inspection), triage cards hide:
        // the expanded island IS the information surface.
        expansionWatcher = store.$islandExpanded
            .removeDuplicates()
            .sink { [weak cards] expanded in
                if expanded { cards?.suppress() } else { cards?.unsuppress() }
            }

        store.onNeedsInput = { [weak cards] _ in
            cards?.refreshFromStore()
        }
        store.onChange = { [weak cards] in
            cards?.refreshFromStore()
        }
        store.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
