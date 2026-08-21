import CoreGraphics
import Foundation
import Combine
import SQLite3

struct HistoricalSession: Identifiable, Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case claude, claudeDesktop, codex, amplifier

        var agent: String {
            switch self {
            case .claude: return "claude-code"
            case .claudeDesktop: return "claude-desktop"
            case .codex: return "codex"
            case .amplifier: return "amplifier"
            }
        }
    }

    var id: String
    var source: Source
    var project: String
    var cwd: String
    var title: String? = nil
    var summary: String
    var lastActivity: Date
    var lastOpened: Date? = nil
    var transcriptPath: String
    var transcriptModifiedAt: Date
    var resumable: Bool
    /// nil for caches written before app-origin detection was added.
    var nativeApp: Bool? = nil

    var agent: String { source.agent }
    var lastUsed: Date { max(lastActivity, lastOpened ?? .distantPast) }

    var syntheticFile: SessionFile {
        SessionFile(
            session: id,
            agent: agent,
            project: project,
            cwd: cwd,
            ts: ISODate.from(lastActivity),
            event: .ended,
            summary: summary
        )
    }
}

/// One display record shared by the rail, overview, and session library.
struct SessionRecord: Identifiable {
    let history: HistoricalSession
    let liveSlot: Slot?
    let pinned: Bool

    var id: String { history.id }
    var isLive: Bool { liveSlot?.isLive == true }
    var slot: Slot { liveSlot ?? Slot(id: id, file: history.syntheticFile, endedAt: history.lastActivity) }
    var file: SessionFile { liveSlot?.file ?? history.syntheticFile }
    var isResumable: Bool { history.resumable }
    var lastUsed: Date { history.lastUsed }
}

/// Persistent, tool-neutral conversation history. Live ASE records still own
/// truth on the rail; this store remembers enough metadata to browse and resume
/// a conversation after its terminal and registry record disappear.
@MainActor
final class SessionHistoryStore: ObservableObject {
    @Published private(set) var entries: [HistoricalSession] = []
    @Published private(set) var scanning = false

    private struct Cache: Codable {
        var v = 1
        var sessions: [String: HistoricalSession] = [:]
    }

    private let home: URL
    private let cacheURL: URL
    private var cache = Cache()
    private var cancellables = Set<AnyCancellable>()
    private var scanTask: Task<Void, Never>?
    private var timer: Timer?
    private var liveIDs = Set<String>()

    init(sessionStore: SessionStore) {
        home = FileManager.default.homeDirectoryForCurrentUser
        if let override = ProcessInfo.processInfo.environment["PERCH_HISTORY"], !override.isEmpty {
            cacheURL = URL(fileURLWithPath: override)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                in: .userDomainMask).first
                ?? home.appendingPathComponent("Library/Application Support")
            cacheURL = base.appendingPathComponent("Perch/history.json")
        }
        load()
        sessionStore.$slots
            .receive(on: RunLoop.main)
            .sink { [weak self] slots in self?.mergeLive(slots) }
            .store(in: &cancellables)

        if sessionStore.demo || ProcessInfo.processInfo.environment["PERCH_SCENARIO"] != nil {
            seedDemoHistory()
        } else {
            refresh()
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshIfVisible() }
            }
        }
    }

    deinit { timer?.invalidate(); scanTask?.cancel() }

    func record(id: String) -> HistoricalSession? { cache.sessions[id] }

    func markOpened(_ id: String) {
        guard var item = cache.sessions[id] else { return }
        item.lastOpened = Date()
        cache.sessions[id] = item
        publishAndSave()
    }

    /// Memoised, because this is the app's idle cost.
    ///
    /// Measured with a sampling profiler on an idle Perch: `allRecords` and the ISO
    /// date parsing under it were the busiest frames in the process, at 4.2% of a core
    /// with the screen ASLEEP. It rebuilds a record per remembered session — 275 of
    /// them on this machine — and it is called from the rail, the roster, the library,
    /// the card, the surface measurement and twice inside this file, several times per
    /// second, for inputs that change once a second at most.
    ///
    /// The key is everything the result depends on: which sessions exist, the live
    /// slots' identity and state, and the pin set. `now` is deliberately absent — it
    /// is not an input to this function, and including it would defeat the cache.
    func allRecords(liveSlots: [Slot]) -> [SessionRecord] {
        let key = Self.recordsKey(entries: entries, liveSlots: liveSlots)
        if let cached = recordsCache, cached.key == key { return cached.records }
        let records = computeAllRecords(liveSlots: liveSlots)
        recordsCache = (key, records)
        return records
    }

    private var recordsCache: (key: String, records: [SessionRecord])?

    /// Cheap, order-sensitive fingerprint. Deliberately includes the pinned set: a pin
    /// changes a record, and a cache that ignored it would leave the violet frame on
    /// the wrong cube until something else happened to invalidate.
    private static func recordsKey(entries: [HistoricalSession],
                                   liveSlots: [Slot]) -> String {
        var parts: [String] = ["e\(entries.count)"]
        for item in entries {
            parts.append(item.id)
            parts.append(String(item.lastActivity.timeIntervalSince1970))
        }
        for slot in liveSlots {
            parts.append(slot.id)
            parts.append(slot.file?.event.rawValue ?? "-")
            parts.append(slot.file?.ts ?? "-")
            parts.append(Prefs.shared.isPinned(sessionID: slot.id) ? "p" : "u")
        }
        return parts.joined(separator: "\u{1F}")
    }

    private func computeAllRecords(liveSlots: [Slot]) -> [SessionRecord] {
        let live = Dictionary(uniqueKeysWithValues: liveSlots.map { ($0.id, $0) })
        var records = entries.map { item in
            SessionRecord(history: item, liveSlot: live[item.id],
                          pinned: Prefs.shared.isPinned(sessionID: item.id))
        }
        let remembered = Set(records.map(\.id))
        // Never hide a live rail slot merely because its emitter is new or
        // intentionally synthetic. Unknown tools are not persisted/resumable,
        // but the live SessionStore remains authoritative while they exist.
        for slot in liveSlots where !remembered.contains(slot.id) {
            guard let file = slot.file else { continue }
            let activity = ISODate.parse(file.ts) ?? Date()
            let item = HistoricalSession(
                id: slot.id,
                source: HistoricalSession.Source(agent: file.agent) ?? .codex,
                project: file.project,
                cwd: file.cwd,
                summary: file.summary,
                lastActivity: activity,
                transcriptPath: "",
                transcriptModifiedAt: activity,
                resumable: false
            )
            records.append(SessionRecord(
                history: item,
                liveSlot: slot,
                pinned: Prefs.shared.isPinned(sessionID: slot.id)
            ))
        }
        return records.sorted { $0.lastUsed > $1.lastUsed }
    }

    /// Events that may pull a session back onto the rail even after the user hid it.
    /// Attention is a debt, and a debt outranks a declutter choice.
    static let attentionEvents: Set<SessionEvent> = [.needsInput, .blocked, .failed]

    /// Rail eligibility for one record. Pure and static so every rule below can be
    /// exercised without a registry scan or the user’s real preference file.
    static func isRailEligible(_ record: SessionRecord, hidden: Bool, now: Date) -> Bool {
        let liveEvent = record.isLive ? record.liveSlot?.file?.event : nil
        // “Remove from rail” declutters; it never mutes. A hidden session that later
        // asks, blocks, or fails comes back — hiding a debt is the one thing this verb
        // must not do. SessionMenu only OFFERS the verb on calm tiles, but a calm tile
        // does not stay calm, so the guarantee has to be enforced here too.
        if hidden {
            guard let event = liveEvent else { return false }
            return attentionEvents.contains(event)
        }
        if record.pinned { return true }
        guard let event = liveEvent else { return false }
        if event == .spawned || event == .working || attentionEvents.contains(event) { return true }
        // Open terminal = honest life: a calm session whose terminal is still open
        // stays on the rail as gray (idle/ready) — no age-off while it can still
        // be returned to. Requires an honest handle.pid; handle-less calm sessions
        // still age off at 24h (we cannot prove they are open).
        if [.idle, .done].contains(event),
           record.liveSlot?.file?.handle?.processAlive == true { return true }
        return now.timeIntervalSince(record.lastUsed) < 24 * 3600
    }

    /// Current attention plus explicit pins. Calm sessions age off the rail after
    /// one day; working/problems/asks remain until their truthful state changes.
    func railRecords(liveSlots: [Slot], now: Date = Date()) -> [SessionRecord] {
        let eligible = allRecords(liveSlots: liveSlots).filter { record in
            Self.isRailEligible(record, hidden: Prefs.shared.isHiddenFromRail(record.id), now: now)
        }
        // PINS FLOAT TO THE TOP. The control is called "Pin to top" and the owner
        // expects it to mean that (2026-08-19), which reverses the M-APP-8 fix-round
        // disposition of "pins affect visibility, not position".
        //
        // Everything that has to move with the cube moves with it for free, because
        // this array is the single order consumed by the rail column, the aligned
        // overview rows, and hover targeting alike. Do not sort anywhere downstream:
        // a second sort is how the rows and the cubes drift out of alignment, and the
        // 1:1 row/cube pairing at a 30pt pitch is what makes cube identity legible.
        //
        // UNPINNED CUBES STILL NEVER REORDER AMONG THEMSELVES: they keep their stable
        // appended live order, so a pin does not shuffle the rest of the fleet — it
        // lifts one cube out and leaves everything else in the same relative place.
        // Non-live records (pinned-but-closed) fall after live slots, ordered by
        // recency for determinism.
        return Self.railOrder(eligible, liveSlots: liveSlots)
    }

    /// Pure so the ordering rule above can be asserted directly.
    static func railOrder(_ records: [SessionRecord], liveSlots: [Slot]) -> [SessionRecord] {
        // uniquingKeysWith, not uniqueKeysWithValues: a duplicated slot id is a bug
        // elsewhere, but it must not take the whole app down from a sort (M-APP-6).
        let liveOrder = Dictionary(liveSlots.enumerated().map { ($0.element.id, $0.offset) },
                                   uniquingKeysWith: { first, _ in first })
        return records.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            let ai = liveOrder[a.id] ?? .max, bi = liveOrder[b.id] ?? .max
            if ai != bi { return ai < bi }
            return a.lastUsed > b.lastUsed
        }
    }

    func overviewRecords(liveSlots: [Slot], now: Date = Date()) -> [SessionRecord] {
        var records = railRecords(liveSlots: liveSlots, now: now)
        let shown = Set(records.map(\.id))
        let recentClosed = allRecords(liveSlots: liveSlots).filter {
            !$0.isLive && !$0.pinned && !shown.contains($0.id)
                && now.timeIntervalSince($0.lastUsed) < 24 * 3600
        }.prefix(3)
        records.append(contentsOf: recentClosed)
        return records
    }

    /// The periodic scan, skipped while the display is asleep.
    ///
    /// A full scan walks every transcript the machine has — 275 sessions here — and the
    /// profiler put it at the top of an IDLE Perch's cost. Nothing it produces can be
    /// seen with the screen off, and `RailWindow` calls `refresh()` outright on wake, so
    /// the rail is current the moment it is visible again. Live session STATE is
    /// unaffected: that comes from the registry, not from here.
    func refreshIfVisible() {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        refresh()
    }

    func refresh() {
        guard scanTask == nil else { return }
        scanning = true
        let root = home
        let existing = cache.sessions
        scanTask = Task { [weak self] in
            let found = await Task.detached(priority: .utility) {
                SessionHistoryScanner.scan(home: root, existing: existing)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.applyScan(found)
            self.scanning = false
            self.scanTask = nil
        }
    }

    private func mergeLive(_ slots: [Slot]) {
        liveIDs = Set(slots.compactMap { $0.isLive ? $0.id : nil })
        var changed = false
        for slot in slots {
            guard let file = slot.file else { continue }
            let source = HistoricalSession.Source(agent: file.agent)
            guard let source else { continue }
            let activity = ISODate.parse(file.ts) ?? Date()
            var item = cache.sessions[file.session] ?? HistoricalSession(
                id: file.session, source: source, project: file.project, cwd: file.cwd,
                summary: file.summary, lastActivity: activity, transcriptPath: "",
                transcriptModifiedAt: activity, resumable: true
            )
            item.source = source
            item.project = file.project.isEmpty ? item.project : file.project
            item.cwd = file.cwd.isEmpty ? item.cwd : file.cwd
            if !file.summary.isEmpty { item.summary = file.summary }
            item.lastActivity = max(item.lastActivity, activity)
            cache.sessions[item.id] = item
            changed = true
        }
        if changed { publishAndSave() }
    }

    private func applyScan(_ found: [HistoricalSession]) {
        let discoveredPaths = Set(found.map(\.transcriptPath))
        for var item in found {
            item.lastOpened = cache.sessions[item.id]?.lastOpened
            cache.sessions[item.id] = item
        }
        for (id, var item) in cache.sessions where !item.transcriptPath.isEmpty
            && !discoveredPaths.contains(item.transcriptPath) && !liveIDs.contains(id) {
            item.resumable = false
            cache.sessions[id] = item
        }
        publishAndSave()
    }

    private func publishAndSave() { publish(save: true) }

    private func publish(save: Bool) {
        entries = cache.sessions.values.sorted { $0.lastUsed > $1.lastUsed }
        guard save else { return }
        do {
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(cache)
            let tmp = cacheURL.deletingLastPathComponent()
                .appendingPathComponent(".history-\(UUID().uuidString).tmp")
            try data.write(to: tmp)
            if FileManager.default.fileExists(atPath: cacheURL.path) {
                _ = try FileManager.default.replaceItemAt(cacheURL, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: cacheURL)
            }
        } catch { /* history is helpful, never launch-critical */ }
    }

    private func load() {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode(Cache.self, from: data) else { return }
        cache = decoded
        entries = decoded.sessions.values.sorted { $0.lastUsed > $1.lastUsed }
    }

    private func seedDemoHistory() {
        // Demo/check runs are deterministic and must never display or rewrite the
        // user's real conversation index that may have been loaded at init.
        cache = Cache()
        entries = []
        let now = Date()
        let samples: [(String, HistoricalSession.Source, String, String, TimeInterval, Bool)] = [
            ("history-minyan", .codex, "minyan-now", "Finished the location-aware minyan list", 2 * 3600, true),
            ("history-shield", .claude, "screen-shield", "Verified the menu-bar protection state", 18 * 3600, true),
            ("history-invoices", .amplifier, "invoice-tool", "Completed the PDF export", 35 * 3600, true),
            ("history-portfolio", .claude, "portfolio", "Paused after the gallery cleanup", 5 * 86400, true),
            ("history-research", .codex, "research", "Transcript removed by cleanup", 12 * 86400, false),
        ]
        for sample in samples {
            let item = HistoricalSession(
                id: sample.0, source: sample.1, project: sample.2,
                cwd: "/Users/demo/dev/\(sample.2)", summary: sample.3,
                lastActivity: now.addingTimeInterval(-sample.4), transcriptPath: sample.0,
                transcriptModifiedAt: now.addingTimeInterval(-sample.4), resumable: sample.5
            )
            cache.sessions[item.id] = item
        }
        publish(save: false)
    }
}

private extension HistoricalSession.Source {
    init?(agent: String) {
        switch agent.lowercased() {
        case "claude", "claude-code": self = .claude
        case "claude-desktop", "claude-app": self = .claudeDesktop
        case "codex": self = .codex
        case "amplifier": self = .amplifier
        default: return nil
        }
    }
}

enum SessionHistoryScanner {
    private struct NativeMetadata {
        var title: String?
        var summary: String?
    }

    static func scan(home: URL, existing: [String: HistoricalSession] = [:]) -> [HistoricalSession] {
        // Two cache records can legitimately share a transcriptPath (e.g. an id
        // migration across app versions); that must never crash (M-APP-6).
        let previousByPath = Dictionary(
            existing.values.filter { !$0.transcriptPath.isEmpty }.map { ($0.transcriptPath, $0) },
            uniquingKeysWith: { a, b in a.lastUsed >= b.lastUsed ? a : b })
        let claudeMetadata = claudeSessionMetadata(home: home)
        let codexMetadata = codexSessionMetadata(home: home)
        return scanClaude(home: home, previous: previousByPath, metadata: claudeMetadata)
            + scanClaudeDesktop(home: home)
            + scanCodex(home: home, previous: previousByPath, metadata: codexMetadata)
            + scanAmplifier(home: home, previous: previousByPath)
    }

    /// Claude Desktop's Cowork/local-agent conversations are durable local
    /// sessions. Regular cloud chats do not expose a supported local history
    /// interface, so this deliberately scans only the app-owned local-agent
    /// records rather than scraping Electron's internal browser database.
    private static func scanClaudeDesktop(home: URL) -> [HistoricalSession] {
        let root = home.appendingPathComponent(
            "Library/Application Support/Claude/local-agent-mode-sessions"
        )
        return files(below: root) {
            $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("local_")
        }.compactMap { url in
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            // account/org/local_<id>.json only. Nested agent artifacts are not
            // user conversations and must not become duplicate sessions.
            guard relative.split(separator: "/").count == 3,
                  let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = compact(string(object["sessionId"])) else { return nil }

            let modified = modificationDate(url)
            let milliseconds = (object["lastActivityAt"] as? NSNumber)?.doubleValue
            let activity = milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
                ?? modified
            let folders = object["userSelectedFolders"] as? [String]
            let cwd = folders?.first ?? ""
            let title = compact(string(object["title"]))
                ?? compact(string(object["initialMessage"]))
            let auditURL = url.deletingPathExtension()
                .appendingPathComponent("audit.jsonl")
            let summary = claudeDesktopSummary(auditURL)
                ?? compact(string(object["initialMessage"]))
                ?? title
                ?? "Saved Claude conversation"
            return HistoricalSession(
                id: id, source: .claudeDesktop,
                project: cwd.isEmpty ? "Claude Desktop" : projectName(cwd: cwd),
                cwd: cwd, title: title, summary: clean(summary),
                lastActivity: activity, transcriptPath: url.path,
                transcriptModifiedAt: modified, resumable: true
            )
        }
    }

    private static func claudeDesktopSummary(_ url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        for record in JSONL.tail(url).reversed() where string(record["type"]) == "assistant" {
            if let text = compact(contentText(record["content"])) { return text }
            if let message = record["message"] as? [String: Any],
               let text = compact(contentText(message["content"])) { return text }
        }
        return nil
    }

    private static func scanClaude(
        home: URL,
        previous: [String: HistoricalSession],
        metadata: [String: NativeMetadata]
    ) -> [HistoricalSession] {
        let root = home.appendingPathComponent(".claude/projects")
        return files(below: root) { $0.pathExtension == "jsonl" }.compactMap { url in
            // Top-level conversations are exactly projects/<encoded-cwd>/<uuid>.jsonl.
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            guard relative.split(separator: "/").count == 2,
                  UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil else { return nil }
            guard var session = cachedOrParse(url, previous: previous, parse: { modified in
                let records = JSONL.headAndTail(url)
                var cwd = "", user = "", assistant = "", customTitle: String?
                for record in records {
                    cwd = string(record["cwd"]) ?? cwd
                    let type = string(record["type"])
                    if type == "custom-title" {
                        customTitle = compact(string(record["customTitle"])) ?? customTitle
                    }
                    let message = record["message"] as? [String: Any]
                    let text = contentText(message?["content"] ?? record["prompt"])
                    if type == "user", !text.isEmpty { user = text }
                    if type == "assistant", !text.isEmpty { assistant = text }
                }
                let project = projectName(cwd: cwd)
                return HistoricalSession(
                    id: url.deletingPathExtension().lastPathComponent, source: .claude,
                    project: project, cwd: cwd, title: customTitle,
                    summary: clean(assistant.isEmpty ? user : assistant),
                    lastActivity: modified, transcriptPath: url.path,
                    transcriptModifiedAt: modified, resumable: true
                )
            }) else { return nil }

            // Prefer Claude's resume-picker title. Older conversations whose
            // stale index no longer points at a transcript get a local fallback
            // from the first user prompt exactly once, then keep it in cache.
            session.title = metadata[session.id]?.title ?? session.title
                ?? SessionPresentation.bestTitle(from: claudePromptCandidates(url),
                                                 project: session.project,
                                                 cwd: session.cwd)
            return session
        }
    }

    private static func scanCodex(
        home: URL,
        previous: [String: HistoricalSession],
        metadata: [String: NativeMetadata]
    ) -> [HistoricalSession] {
        let root = home.appendingPathComponent(".codex/sessions")
        return files(below: root) { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
            .compactMap { url in
                guard var session = cachedOrParse(url, previous: previous, parse: { modified in
                    guard let meta = JSONL.first(url),
                          string(meta["type"]) == "session_meta",
                          let payload = meta["payload"] as? [String: Any] else { return nil }
                    let source = payload["source"] as? [String: Any]
                    if string(payload["thread_source"]) == "subagent" || source?["subagent"] != nil { return nil }
                    let id = string(payload["session_id"]) ?? string(payload["id"])
                        ?? UUIDPattern.last(in: url.lastPathComponent) ?? ""
                    guard !id.isEmpty else { return nil }
                    let cwd = string(payload["cwd"]) ?? ""
                    var user = "", assistant = ""
                    for record in JSONL.tail(url) {
                        guard let p = record["payload"] as? [String: Any] else { continue }
                        let type = string(p["type"])
                        if type == "user_message" { user = string(p["message"]) ?? user }
                        if type == "agent_message" { assistant = string(p["message"]) ?? assistant }
                        if type == "task_complete" { assistant = string(p["last_agent_message"]) ?? assistant }
                        if type == "item_completed", let item = p["item"] as? [String: Any] {
                            let text = contentText(item["content"])
                            if string(item["type"]) == "UserMessage", !text.isEmpty { user = text }
                            if string(item["type"]) == "AgentMessage", !text.isEmpty { assistant = text }
                        }
                    }
                    return HistoricalSession(
                        id: id, source: .codex, project: projectName(cwd: cwd), cwd: cwd,
                        summary: clean(assistant.isEmpty ? user : assistant), lastActivity: modified,
                        transcriptPath: url.path, transcriptModifiedAt: modified, resumable: true,
                        nativeApp: codexIsNativeApp(payload)
                    )
                }) else { return nil }
                // This also migrates an unchanged transcript cached before Perch
                // learned the difference between Codex CLI and the desktop app.
                if let meta = JSONL.first(url)?["payload"] as? [String: Any] {
                    session.nativeApp = codexIsNativeApp(meta)
                }
                if let native = metadata[session.id] {
                    session.title = native.title ?? session.title
                    session.summary = native.summary ?? session.summary
                }
                if session.title == nil {
                    session.title = SessionPresentation.bestTitle(
                        from: codexPromptCandidates(url),
                        project: session.project, cwd: session.cwd)
                }
                return session
            }
    }

    private static func scanAmplifier(home: URL, previous: [String: HistoricalSession]) -> [HistoricalSession] {
        let root = home.appendingPathComponent(".amplifier/projects")
        return files(below: root) { $0.lastPathComponent == "metadata.json" }.compactMap { metadataURL in
            let sessionDir = metadataURL.deletingLastPathComponent()
            guard UUID(uuidString: sessionDir.lastPathComponent) != nil else { return nil }
            guard let data = try? Data(contentsOf: metadataURL),
                  let metadata = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let nativeTitle = compact(string(metadata["name"]))
            let nativeSummary = compact(string(metadata["description"]))
            let eventsURL = sessionDir.appendingPathComponent("events.jsonl")
            let sourceURL = FileManager.default.fileExists(atPath: eventsURL.path) ? eventsURL : metadataURL
            guard var session = cachedOrParse(sourceURL, previous: previous, parse: { modified in
                let id = string(metadata["session_id"]) ?? sessionDir.lastPathComponent
                let cwd = string(metadata["working_dir"]) ?? ""
                var task = "", answer = ""
                for record in JSONL.tail(eventsURL) {
                    let event = string(record["event"])
                    let data = record["data"] as? [String: Any]
                    if event == "prompt:submit" { task = string(data?["prompt"]) ?? task }
                    if event == "content_block:end" {
                        let block = data?["block"] as? [String: Any]
                        answer = string(block?["text"]) ?? answer
                    }
                }
                return HistoricalSession(
                    id: id, source: .amplifier, project: projectName(cwd: cwd), cwd: cwd,
                    summary: clean(answer.isEmpty ? task : answer), lastActivity: modified,
                    transcriptPath: sourceURL.path, transcriptModifiedAt: modified, resumable: true
                )
            }) else { return nil }
            session.title = nativeTitle ?? session.title
                ?? SessionPresentation.bestTitle(from: amplifierPromptCandidates(eventsURL),
                                                 project: session.project,
                                                 cwd: session.cwd)
            session.summary = nativeSummary ?? session.summary
            return session
        }
    }

    private static func claudeSessionMetadata(home: URL) -> [String: NativeMetadata] {
        let root = home.appendingPathComponent(".claude/projects")
        var result: [String: NativeMetadata] = [:]
        for url in files(below: root, matching: { $0.lastPathComponent == "sessions-index.json" }) {
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let entries = object["entries"] as? [[String: Any]] else { continue }
            for entry in entries {
                guard let id = string(entry["sessionId"]), !id.isEmpty else { continue }
                let title = compact(string(entry["summary"]))
                let fallback = compact(string(entry["firstPrompt"]))
                result[id] = NativeMetadata(title: title ?? fallback, summary: nil)
            }
        }
        return result
    }

    /// The user's first few prompts, in order — not just the first one.
    ///
    /// The first prompt is frequently not the useful one: Claude Code injects
    /// `<local-command-caveat>` wrapper text into the user's own turn (it titled two of
    /// this machine's recent sessions), and a real session often opens with a greeting,
    /// a slash command, or a pasted stack trace. `TitleQuality` scores these and picks.
    private static func claudePromptCandidates(_ url: URL) -> [String] {
        var out: [String] = []
        for record in JSONL.prefix(url) where string(record["type"]) == "user" {
            let message = record["message"] as? [String: Any]
            let text = contentText(message?["content"] ?? record["prompt"])
            if !text.isEmpty { out.append(text) }
            if out.count >= TitleQuality.candidateDepth { break }
        }
        return out
    }

    private static func codexPromptCandidates(_ url: URL) -> [String] {
        var out: [String] = []
        for record in JSONL.prefix(url) {
            guard let payload = record["payload"] as? [String: Any] else { continue }
            let type = string(payload["type"])
            if type == "user_message", let text = compact(string(payload["message"])) {
                out.append(text)
            } else if type == "message", string(payload["role"]) == "user" {
                let text = contentText(payload["content"])
                if !text.isEmpty { out.append(text) }
            }
            if out.count >= TitleQuality.candidateDepth { break }
        }
        return out
    }

    private static func codexIsNativeApp(_ payload: [String: Any]) -> Bool {
        let source = string(payload["source"])?.lowercased() ?? ""
        let originator = string(payload["originator"])?.lowercased() ?? ""
        return source == "vscode" || originator.contains("codex desktop")
    }

    private static func amplifierPromptCandidates(_ url: URL) -> [String] {
        var out: [String] = []
        for record in JSONL.prefix(url) where string(record["event"]) == "prompt:submit" {
            let data = record["data"] as? [String: Any]
            if let prompt = compact(string(data?["prompt"])) { out.append(prompt) }
            if out.count >= TitleQuality.candidateDepth { break }
        }
        return out
    }

    /// Codex has already done the naming work for its own thread picker. Reading
    /// that local SQLite index gives Perch the same title and preview without an
    /// API key, network request, or second model invocation.
    private static func codexSessionMetadata(home: URL) -> [String: NativeMetadata] {
        let root = home.appendingPathComponent(".codex")
        let databases = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ))?.filter { $0.lastPathComponent.hasPrefix("state_") && $0.pathExtension == "sqlite" }
            .sorted { modificationDate($0) < modificationDate($1) } ?? []

        var result: [String: NativeMetadata] = [:]
        for url in databases {
            var database: OpaquePointer?
            let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
            guard sqlite3_open_v2(url.path, &database, flags, nil) == SQLITE_OK,
                  let database else {
                if database != nil { sqlite3_close(database) }
                continue
            }
            defer { sqlite3_close(database) }

            let current = """
                SELECT id,
                       COALESCE(NULLIF(name, ''), NULLIF(title, '')),
                       COALESCE(NULLIF(preview, ''), NULLIF(first_user_message, ''))
                FROM threads
                """
            let legacy = """
                SELECT id,
                       NULLIF(title, ''),
                       COALESCE(NULLIF(preview, ''), NULLIF(first_user_message, ''))
                FROM threads
                """
            var statement: OpaquePointer?
            if sqlite3_prepare_v2(database, current, -1, &statement, nil) != SQLITE_OK {
                sqlite3_finalize(statement)
                statement = nil
                guard sqlite3_prepare_v2(database, legacy, -1, &statement, nil) == SQLITE_OK else {
                    sqlite3_finalize(statement)
                    continue
                }
            }
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let id = sqliteString(statement, column: 0), !id.isEmpty else { continue }
                result[id] = NativeMetadata(
                    title: compact(sqliteString(statement, column: 1)),
                    summary: compact(sqliteString(statement, column: 2))
                )
            }
        }
        return result
    }

    private static func cachedOrParse(
        _ url: URL,
        previous: [String: HistoricalSession],
        parse: (Date) -> HistoricalSession?
    ) -> HistoricalSession? {
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if var cached = previous[url.path], cached.transcriptModifiedAt == modified {
            cached.resumable = true
            // The transcript mtime is the durable activity clock. Older watcher
            // versions re-announced recovered transcripts with their restart time;
            // clamping cached history here repairs those inflated ages on scan.
            cached.lastActivity = modified
            return cached
        }
        return parse(modified)
    }

    private static func files(below root: URL, matching: (URL) -> Bool) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter(matching)
    }

    private static func projectName(cwd: String) -> String {
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? "Saved session" : name
    }

    private static func clean(_ text: String) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \Character.isWhitespace).joined(separator: " ")
        if oneLine.isEmpty { return "Saved session" }
        return String(oneLine.prefix(180))
    }

    private static func compact(_ text: String?) -> String? {
        guard let text else { return nil }
        let oneLine = text.split(whereSeparator: \Character.isWhitespace).joined(separator: " ")
        guard !oneLine.isEmpty else { return nil }
        return String(oneLine.prefix(180))
    }

    private static func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            ?? .distantPast
    }

    private static func sqliteString(_ statement: OpaquePointer?, column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: bytes)
    }

    private static func string(_ value: Any?) -> String? { value as? String }

    private static func contentText(_ value: Any?) -> String {
        if let text = value as? String { return text }
        guard let blocks = value as? [[String: Any]] else { return "" }
        return blocks.compactMap { string($0["text"]) }.joined(separator: " ")
    }
}

private enum UUIDPattern {
    static func last(in value: String) -> String? {
        let pattern = #"([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: value, range: NSRange(value.startIndex..., in: value)).last,
              let range = Range(match.range(at: 1), in: value) else { return nil }
        return String(value[range])
    }
}

private enum JSONL {
    static func first(_ url: URL) -> [String: Any]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        while data.count < 8 * 1024 * 1024 {
            guard let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty else { break }
            data.append(chunk)
            if let newline = data.firstIndex(of: 10) {
                return object(Data(data[..<newline]))
            }
        }
        return object(data)
    }

    static func tail(_ url: URL, bytes: Int = 8 * 1024 * 1024) -> [[String: Any]] {
        guard let handle = try? FileHandle(forReadingFrom: url),
              let size = try? handle.seekToEnd() else { return [] }
        defer { try? handle.close() }
        let count = min(UInt64(bytes), size)
        try? handle.seek(toOffset: size - count)
        guard let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: 10, omittingEmptySubsequences: true)
        if count < size, !lines.isEmpty { lines.removeFirst() }
        return lines.compactMap { object(Data($0)) }
    }

    static func prefix(_ url: URL, bytes: Int = 256 * 1024) -> [[String: Any]] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: bytes), !data.isEmpty else { return [] }
        var lines = data.split(separator: 10, omittingEmptySubsequences: true)
        if data.count == bytes, data.last != 10, !lines.isEmpty { lines.removeLast() }
        return lines.compactMap { object(Data($0)) }
    }

    static func headAndTail(_ url: URL) -> [[String: Any]] {
        var records: [[String: Any]] = []
        if let first = first(url) { records.append(first) }
        records.append(contentsOf: tail(url))
        return records
    }

    private static func object(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
