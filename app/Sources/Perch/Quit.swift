import AppKit
import Foundation

/// Quitting Perch, which is not just `NSApp.terminate`.
///
/// The LaunchAgent that runs Perch has `KeepAlive: true`, so terminating the process
/// makes launchd start it again within a second. Until now the only way to actually
/// stop Perch was `launchctl bootout` from a terminal — which is fine for the author
/// and absurd for anyone else, and it is why PROJECT.md §11 has carried "no Quit" as
/// an open item.
///
/// So Quit unloads the agent first and then exits. That means Perch stays gone until
/// it is started again deliberately, which the UI says out loud rather than leaving
/// the user to discover it: the app is not yet packaged, so there is no Applications
/// icon to double-click.
enum Quit {
    /// The launchd label the installer uses.
    static let serviceLabel = "com.perch.app"

    static var serviceTarget: String { "gui/\(getuid())/\(serviceLabel)" }

    /// Bootout, then terminate.
    ///
    /// `bootout` normally kills the process itself, so the terminate below is the path
    /// for a Perch started by hand (`tools/perch-dev run`), where no service exists to
    /// unload. Failure to unload is deliberately ignored: a Quit button that refuses to
    /// quit because launchctl said something unexpected is worse than one that leaves a
    /// service entry behind.
    @MainActor
    static func perform() {
        let target = serviceTarget
        Task.detached(priority: .userInitiated) {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            task.arguments = ["bootout", target]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            task.waitUntilExit()
            await MainActor.run { NSApp.terminate(nil) }
        }
    }
}
