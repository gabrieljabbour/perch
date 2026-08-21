import AppKit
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

    /// How the island's silhouette is filled. `solid` is the near-black bezel look
    /// Perch shipped with; `glass` is a translucent material that picks up the
    /// wallpaper behind it.
    enum Appearance: String, Codable, CaseIterable {
        case solid, glass
    }

    private struct Store: Codable {
        var v: Int = 5
        var icons: [String: Icon] = [:]
        var aliases: [String: String] = [:]
        var pinnedSessionIDs: Set<String> = []
        /// The one-shot first-run greeting has played. v4; existing installs are
        /// migrated to `true` in load() so only a genuinely fresh store offers it.
        var hasSeenWelcome: Bool = false
        /// Sessions the user removed from the rail by hand ("Remove from rail").
        /// They stay searchable in the library, and a later needs_input/blocked/failed
        /// puts them back on the rail — see SessionHistoryStore.isRailEligible.
        var hiddenRailSessions: Set<String> = []

        // MARK: v5 — the settings surface
        //
        // Every default below is TODAY'S BEHAVIOUR, so an existing install that has
        // never opened Settings looks and behaves exactly as it did before v5. A
        // preference whose default changes the app is a preference that breaks it for
        // everyone who never asked for it.

        /// The face. Off stops the 15Hz eye model as well as hiding the eyes, and
        /// removes the eye row from the collapsed rail's height.
        var showEyes: Bool = true
        var appearance: Appearance = .solid
        /// Which screen edge the island lives on. Right is where it has always been.
        var placement: IslandEdge = .right
        /// Hide the island entirely until the cursor reaches the screen edge.
        var hideUntilHover: Bool = false

        private enum CodingKeys: String, CodingKey {
            case v, icons, aliases, pinnedSessionIDs, hiddenRailSessions, hasSeenWelcome
            case showEyes, appearance, hideUntilHover, placement
        }

        init() {}

        /// v1 stores contain only `v` and `icons`. Decode every collection with a
        /// default so adding aliases never makes an existing preference file unreadable.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
            icons = try c.decodeIfPresent([String: Icon].self, forKey: .icons) ?? [:]
            aliases = try c.decodeIfPresent([String: String].self, forKey: .aliases) ?? [:]
            pinnedSessionIDs = try c.decodeIfPresent(Set<String>.self, forKey: .pinnedSessionIDs) ?? []
            hiddenRailSessions = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenRailSessions) ?? []
            hasSeenWelcome = try c.decodeIfPresent(Bool.self, forKey: .hasSeenWelcome) ?? false
            // Absent (any pre-v5 file) means "the way it was", not "off".
            showEyes = try c.decodeIfPresent(Bool.self, forKey: .showEyes) ?? true
            hideUntilHover = try c.decodeIfPresent(Bool.self, forKey: .hideUntilHover) ?? false
            // Enums decode via their RAW STRING, not via the enum, so a value this
            // build does not know costs one setting instead of the whole file.
            // Decoding `Appearance` directly threw on "hologram" and took `showEyes`
            // and `hideUntilHover` down with it — a future version's placement, or a
            // hand-edited typo, would silently revert every other preference the user
            // had set. Found by fuzzing the store.
            let appearanceRaw = try c.decodeIfPresent(String.self, forKey: .appearance)
            appearance = appearanceRaw.flatMap(Appearance.init(rawValue:)) ?? .solid
            let placementRaw = try c.decodeIfPresent(String.self, forKey: .placement)
            placement = placementRaw.flatMap(IslandEdge.init(rawValue:)) ?? .right
        }
    }

    @Published private var store = Store()

    /// PERCH_PREFS redirects the store, so a check can exercise icons without
    /// touching the user's real preferences — the same isolation ASE_HOME gives the
    /// registry, and the same bug it prevents (a test asserting against live data).
    private let url: URL

    private static func defaultURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["PERCH_PREFS"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Perch/prefs.json")
    }

    private init() {
        url = Self.defaultURL()
        load()
    }

    /// Test seam: a store rooted at a throwaway file, leaving `shared` untouched.
    init(url: URL) {
        self.url = url
        load()
    }

    // MARK: Lookup

    /// The icon for a session, or nil. Falls through cwd -> project -> agent so an
    /// icon set on a worktree also covers a differently-named session in it.
    func icon(for f: SessionFile) -> Icon? {
        for key in Self.keys(for: f) {
            if let i = store.icons[key], !i.isEmpty { return i }
        }
        return nil
    }

    /// A short user name for a conversation. New aliases are session-specific;
    /// the older cwd -> project -> agent chain remains as a migration fallback.
    func alias(for f: SessionFile) -> String? {
        for key in Self.aliasKeys(for: f) {
            if let alias = store.aliases[key] { return alias }
        }
        return nil
    }

    /// Pins belong to an exact conversation, unlike project icons and aliases.
    /// A resumed Claude/Codex/Amplifier chat keeps its session id, so the pin
    /// follows that chat without pinning every future session in the same folder.
    func isPinned(sessionID: String) -> Bool {
        store.pinnedSessionIDs.contains(sessionID)
    }

    /// Returns the canonical short title accepted by the store. Whitespace is
    /// collapsed so pasted or dictated names remain tidy and predictable.
    nonisolated static func validatedAlias(_ value: String) -> String? {
        let candidate = value.split(whereSeparator: \Character.isWhitespace)
            .joined(separator: " ")
        guard !candidate.isEmpty,
              candidate.count <= 48 else { return nil }
        return candidate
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

    /// Session identity comes first for titles so two chats in the same project
    /// can have different names. Older project aliases still resolve after it.
    static func aliasKeys(for f: SessionFile) -> [String] {
        var out: [String] = []
        if !f.session.isEmpty { out.append("session:" + f.session) }
        out.append(contentsOf: keys(for: f))
        return out
    }

    static func primaryAliasKey(for f: SessionFile) -> String? { aliasKeys(for: f).first }

    // MARK: Mutation

    func set(_ icon: Icon, for f: SessionFile) {
        guard let key = Self.primaryKey(for: f) else { return }
        store.icons[key] = icon
        save()
    }

    /// Persists a validated short title on the session key ONLY.
    /// Returns false without changing preferences when the value or session has no
    /// valid identity, which lets a future editor keep invalid input on screen.
    ///
    /// Never falls back to a folder/project key: a rename stored at `cwd:` poisons
    /// every future chat opened from that folder — the owner hit this live when a
    /// rename landed on `cwd:~` and every new session displayed that old title
    /// (there is also no UI affordance to clear an alias, so the poisoning was
    /// permanent). Failing the rename is honest; a global mislabel is not.
    @discardableResult
    func setAlias(_ value: String, for f: SessionFile) -> Bool {
        guard let alias = Self.validatedAlias(value),
              !f.session.isEmpty else { return false }
        store.aliases["session:" + f.session] = alias
        save()
        return true
    }

    /// Clears every key this session matches, not just the most specific one —
    /// otherwise "Clear icon" appears to do nothing when the icon came from a
    /// project-level entry.
    // MARK: Remove from rail

    func hideFromRail(_ sessionID: String) {
        guard !sessionID.isEmpty else { return }
        store.hiddenRailSessions.insert(sessionID)
        save()
    }

    func restoreAllHiddenFromRail() { store.hiddenRailSessions = []; save() }

    func isHiddenFromRail(_ sessionID: String) -> Bool { store.hiddenRailSessions.contains(sessionID) }

    var hiddenFromRailCount: Int { store.hiddenRailSessions.count }

    // MARK: First-run greeting

    /// True exactly once per install: until the greeting has been left by any path.
    var shouldShowWelcome: Bool { !store.hasSeenWelcome }

    func markWelcomeSeen() {
        store.hasSeenWelcome = true
        save()
    }

    // MARK: Settings (v5)

    var showEyes: Bool { store.showEyes }
    var appearance: Appearance { store.appearance }
    var hideUntilHover: Bool { store.hideUntilHover }

    func setShowEyes(_ on: Bool) {
        guard store.showEyes != on else { return }
        store.showEyes = on
        save()
    }

    func setAppearance(_ appearance: Appearance) {
        guard store.appearance != appearance else { return }
        store.appearance = appearance
        save()
    }

    var placement: IslandEdge { store.placement }

    /// Refuses an edge the Dock owns rather than storing a placement that cannot
    /// work — the picker disables it too, but a hand-edited prefs file must not be
    /// able to put the island under the Dock either.
    @discardableResult
    func setPlacement(_ edge: IslandEdge) -> Bool {
        guard DockPresence.isAvailable(edge, screen: NSScreen.main) else { return false }
        guard store.placement != edge else { return true }
        store.placement = edge
        save()
        return true
    }

    func setHideUntilHover(_ on: Bool) {
        guard store.hideUntilHover != on else { return }
        store.hideUntilHover = on
        save()
    }

    func clear(for f: SessionFile) {
        for key in Self.keys(for: f) { store.icons.removeValue(forKey: key) }
        save()
    }

    /// Clears every matching alias fallback, mirroring icon clearing semantics.
    func clearAlias(for f: SessionFile) {
        for key in Self.aliasKeys(for: f) { store.aliases.removeValue(forKey: key) }
        save()
    }

    func setPinned(_ pinned: Bool, sessionID: String) {
        guard !sessionID.isEmpty else { return }
        if pinned {
            store.pinnedSessionIDs.insert(sessionID)
        } else {
            store.pinnedSessionIDs.remove(sessionID)
        }
        save()
    }

    func togglePinned(sessionID: String) {
        setPinned(!isPinned(sessionID: sessionID), sessionID: sessionID)
    }

    // MARK: Persistence — same tmp+rename discipline as the ASE registry

    private func load() {
        // A prefs file that exists on disk at all (even `{}`, a v1 icons-only
        // file, or a hand edit) proves an existing install; only an absent file
        // (or an unreadable one — fail open, treat as fresh) offers the greeting.
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(Store.self, from: data) else { return }
        decoded.hasSeenWelcome = true
        // Old or hand-edited files do not get to bypass the same invariant enforced
        // by setAlias. Valid surrounding whitespace is normalized on the next save.
        decoded.aliases = decoded.aliases.reduce(into: [:]) { valid, entry in
            if let alias = Self.validatedAlias(entry.value) { valid[entry.key] = alias }
        }
        decoded.v = max(decoded.v, 5)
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
