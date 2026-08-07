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
            // Click = go. The keel already shows this session's detail on hover, so a
            // read-only spotlight card would be a second answer to the same question;
            // the card panel keeps the destructive verbs, which must not live on a
            // surface that appears and disappears with the cursor.
            guard let f = slot.file else { return }
            let result = FocusEngine.focus(handle: f.handle, cwd: f.cwd,
                                           project: f.project.isEmpty ? "session" : f.project)
            store.report(focus: FocusEngine.lastPermissionError ?? result.message)
            FocusEngine.lastPermissionError = nil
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
