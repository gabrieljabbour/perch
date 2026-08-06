import AppKit

// Perch: calm agent-supervision overlay. Menu-bar accessory app — no Dock icon,
// the rail floats above other windows on the right screen edge.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
MainActor.assumeIsolated {
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
