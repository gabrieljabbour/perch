import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: SessionStore?
    private var rail: RailWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = SessionStore()
        self.store = store

        // The rail now owns one unified surface: hover shows the overview, a cube
        // pins detail inside the notch, and Open Session is still the only action
        // that hands focus to a terminal.
        let rail = RailWindow(store: store)
        self.rail = rail
        store.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
