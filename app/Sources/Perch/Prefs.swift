import Foundation
import SwiftUI

/// Per-session user choices, persisted. Perch's first preference store.
///
/// Keyed by **cwd**, then project, then agent — never by session id: session uuids are
/// per-run, so an icon keyed to one would evaporate the next time you started that
/// agent, which is the opposite of what an icon is for. `cwd` is the stable identity
/// of a worktree; `project` is only a basename and collides (two repos both called
/// `app`), so it is the fallback rather than the key.
@MainActor
final class Prefs: ObservableObject {
    static let shared = Prefs()

    /// What the user picked to represent a session. An SF Symbol wins over an emoji
    /// if somehow both are set.
    struct Icon: Codable, Equatable {
        var symbol: String?
        var emoji: String?

        var isEmpty: Bool { (symbol ?? "").isEmpty && (emoji ?? "").isEmpty }
    }

    private struct Store: Codable {
        var v: Int = 1
        var icons: [String: Icon] = [:]
    }

    @Published private var store = Store()

    /// PERCH_PREFS redirects the store, so a check can exercise icons without
    /// touching the user's real preferences — the same isolation ASE_HOME gives the
    /// registry, and the same bug it prevents (a test asserting against live data).
    private let url: URL = {
        if let override = ProcessInfo.processInfo.environment["PERCH_PREFS"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Perch/prefs.json")
    }()

    private init() { load() }

    // MARK: Lookup

    /// The icon for a session, or nil. Falls through cwd -> project -> agent so an
    /// icon set on a worktree also covers a differently-named session in it.
    func icon(for f: SessionFile) -> Icon? {
        for key in Self.keys(for: f) {
            if let i = store.icons[key], !i.isEmpty { return i }
        }
        return nil
    }

    /// Most specific first — the order both lookup and assignment use.
    static func keys(for f: SessionFile) -> [String] {
        var out: [String] = []
        if !f.cwd.isEmpty { out.append("cwd:" + f.cwd) }
        if !f.project.isEmpty { out.append("project:" + f.project) }
        if !f.agent.isEmpty { out.append("agent:" + f.agent) }
        return out
    }

    /// Where a new choice lands: the most specific key available.
    static func primaryKey(for f: SessionFile) -> String? { keys(for: f).first }

    // MARK: Mutation

    func set(_ icon: Icon, for f: SessionFile) {
        guard let key = Self.primaryKey(for: f) else { return }
        store.icons[key] = icon
        save()
    }

    /// Clears every key this session matches, not just the most specific one —
    /// otherwise "Clear icon" appears to do nothing when the icon came from a
    /// project-level entry.
    func clear(for f: SessionFile) {
        for key in Self.keys(for: f) { store.icons.removeValue(forKey: key) }
        save()
    }

    // MARK: Persistence — same tmp+rename discipline as the ASE registry

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(Store.self, from: data) else { return }
        store = decoded
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(store)
            let tmp = url.deletingLastPathComponent()
                .appendingPathComponent(".prefs-\(UUID().uuidString).tmp")
            try data.write(to: tmp)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } else {
                // replaceItemAt requires a destination. On a fresh install the
                // first icon choice otherwise appeared for this run but was never
                // persisted, because the error was intentionally swallowed below.
                try FileManager.default.moveItem(at: tmp, to: url)
            }
        } catch {
            // Fail-open: a preference that cannot be saved must not take the app with
            // it. The choice still applies for this run.
        }
    }

    // MARK: The offered choices

    /// Curated rather than the whole SF Symbols catalogue: a menu you can scan beats a
    /// menu you have to search, and every one of these reads at 24pt.
    static let symbols: [(String, String)] = [
        ("Terminal", "terminal"), ("Code", "chevron.left.forwardslash.chevron.right"),
        ("Hammer", "hammer.fill"), ("Wrench", "wrench.adjustable.fill"),
        ("Flask", "flask.fill"), ("Rocket", "paperplane.fill"),
        ("Globe", "globe"), ("Server", "server.rack"),
        ("Database", "cylinder.split.1x2.fill"), ("Cloud", "cloud.fill"),
        ("Money", "banknote.fill"), ("Chart", "chart.line.uptrend.xyaxis"),
        ("Book", "book.closed.fill"), ("Pencil", "pencil"),
        ("Brain", "brain.head.profile"), ("Bug", "ant.fill"),
        ("Lock", "lock.fill"), ("Gear", "gearshape.fill"),
        ("Star", "star.fill"), ("Heart", "heart.fill"),
    ]

    /// Emoji as a fixed set instead of a text field: an accessory app with no window
    /// cannot pop a focused text field without activating itself and stealing focus,
    /// which is the one thing this app must never do.
    static let emoji: [String] = ["🐦", "🔥", "🌵", "🐙", "🍋", "🌷",
                                  "🧪", "🚀", "🧠", "💰", "📚", "🎯"]
}
