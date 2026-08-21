import Combine

/// Owns only the unified surface's navigation and pinning state.
///
/// SessionStore remains the source of truth for agent/session data. Keeping this
/// coordinator separate prevents view interactions (hover, selection, rename)
/// from accidentally changing slot ordering, agent state, or rail geometry.
@MainActor
final class PerchInteractionCoordinator: ObservableObject {
    typealias SessionID = String

    enum State: Equatable, Sendable {
        case collapsed
        case transientOverview
        case pinnedOverview
        case pinnedDetail(SessionID)
        case rename(SessionID)
        case library
        case libraryDetail(SessionID)
        case libraryRename(SessionID)
        /// The first-run greeting: a pinned surface with no session behind it.
        case welcome
        /// Preferences: like the greeting, a pinned surface with no session behind it.
        case settings

        var isPinned: Bool {
            switch self {
            case .pinnedOverview, .pinnedDetail, .rename,
                 .library, .libraryDetail, .libraryRename, .welcome, .settings:
                return true
            case .collapsed, .transientOverview:
                return false
            }
        }

        var selectedSessionID: SessionID? {
            switch self {
            case let .pinnedDetail(sessionID), let .rename(sessionID),
                 let .libraryDetail(sessionID), let .libraryRename(sessionID):
                return sessionID
            case .collapsed, .transientOverview, .pinnedOverview, .library, .welcome,
                 .settings:
                return nil
            }
        }
    }

    enum Event: Equatable, Sendable {
        case hoverEntered
        case hoverLeft
        case pin
        case showLibrary
        case select(SessionID)
        case back
        case beginRename
        case cancelRename
        case finishRename
        case collapse
        case escape
        case showWelcome
        case showSettings
    }

    @Published private(set) var state: State

    init(state: State = .collapsed) {
        self.state = state
    }

    /// Applies an event only when the transition is legal from the current state.
    /// Returns false for events the current surface cannot perform (for example,
    /// beginning a rename before a detail is selected).
    @discardableResult
    func send(_ event: Event) -> Bool {
        guard let next = Self.nextState(from: state, event: event) else { return false }
        if next != state { state = next }
        return true
    }

    @discardableResult func hoverEntered() -> Bool { send(.hoverEntered) }
    @discardableResult func hoverLeft() -> Bool { send(.hoverLeft) }
    @discardableResult func pin() -> Bool { send(.pin) }
    @discardableResult func showLibrary() -> Bool { send(.showLibrary) }
    @discardableResult func select(_ sessionID: SessionID) -> Bool { send(.select(sessionID)) }
    @discardableResult func back() -> Bool { send(.back) }
    @discardableResult func beginRename() -> Bool { send(.beginRename) }
    @discardableResult func cancelRename() -> Bool { send(.cancelRename) }
    @discardableResult func finishRename() -> Bool { send(.finishRename) }
    @discardableResult func collapse() -> Bool { send(.collapse) }
    @discardableResult func escape() -> Bool { send(.escape) }
    @discardableResult func showWelcome() -> Bool { send(.showWelcome) }
    @discardableResult func showSettings() -> Bool { send(.showSettings) }

    /// Pure reducer used by both the coordinator and focused transition tests.
    /// nil means the event is illegal in the supplied state. Legal no-ops are
    /// explicit so hover polling cannot disturb a pinned surface.
    nonisolated static func nextState(from state: State, event: Event) -> State? {
        switch (state, event) {
        // Hover owns only the transient overview. It never unpins a surface.
        case (.collapsed, .hoverEntered):
            return .transientOverview
        case (.transientOverview, .hoverEntered):
            return .transientOverview
        case (.transientOverview, .hoverLeft):
            return .collapsed
        case (.collapsed, .hoverLeft):
            return .collapsed
        case (.pinnedOverview, .hoverEntered), (.pinnedOverview, .hoverLeft):
            return state
        case (.pinnedDetail, .hoverEntered), (.pinnedDetail, .hoverLeft):
            return state
        case (.rename, .hoverEntered), (.rename, .hoverLeft):
            return state
        case (.library, .hoverEntered), (.library, .hoverLeft),
             (.libraryDetail, .hoverEntered), (.libraryDetail, .hoverLeft),
             (.libraryRename, .hoverEntered), (.libraryRename, .hoverLeft):
            return state
        case (.welcome, .hoverEntered), (.welcome, .hoverLeft),
             (.settings, .hoverEntered), (.settings, .hoverLeft):
            return state

        // Pinning promotes an overview; it does not toggle or close one.
        case (.collapsed, .pin), (.transientOverview, .pin), (.pinnedOverview, .pin),
             (.welcome, .pin), (.settings, .pin):
            return .pinnedOverview

        case (.transientOverview, .showLibrary), (.pinnedOverview, .showLibrary):
            return .library

        // A cube or overview row may open detail directly. Rename intentionally
        // rejects selection changes until the edit is finished or cancelled.
        case let (.collapsed, .select(sessionID)),
             let (.transientOverview, .select(sessionID)),
             let (.pinnedOverview, .select(sessionID)),
             let (.pinnedDetail, .select(sessionID)),
             let (.welcome, .select(sessionID)),
             let (.settings, .select(sessionID)):
            return .pinnedDetail(sessionID)

        case let (.library, .select(sessionID)),
             let (.libraryDetail, .select(sessionID)):
            return .libraryDetail(sessionID)

        case (.pinnedDetail, .back):
            return .pinnedOverview
        case let (.rename(sessionID), .back):
            return .pinnedDetail(sessionID)
        case (.library, .back):
            return .pinnedOverview
        case (.libraryDetail, .back):
            return .library
        case let (.libraryRename(sessionID), .back):
            return .libraryDetail(sessionID)

        case let (.pinnedDetail(sessionID), .beginRename):
            return .rename(sessionID)
        case let (.libraryDetail(sessionID), .beginRename):
            return .libraryRename(sessionID)
        case let (.rename(sessionID), .cancelRename),
             let (.rename(sessionID), .finishRename):
            return .pinnedDetail(sessionID)
        case let (.libraryRename(sessionID), .cancelRename),
             let (.libraryRename(sessionID), .finishRename):
            return .libraryDetail(sessionID)

        // The greeting may be recalled from anywhere. It replaces whatever is
        // on the surface; leaving it is one of the exits above.
        case (_, .showWelcome):
            return .welcome

        // Settings behaves the same way: reachable from any state, left by any exit.
        case (_, .showSettings):
            return .settings

        // Explicit collapse is idempotent and is valid from every state.
        case (_, .collapse):
            return .collapsed

        // Escape cancels an in-progress rename before it closes the surface.
        case let (.rename(sessionID), .escape):
            return .pinnedDetail(sessionID)
        case let (.libraryRename(sessionID), .escape):
            return .libraryDetail(sessionID)
        case (.collapsed, .escape):
            return .collapsed
        case (.transientOverview, .escape),
             (.pinnedOverview, .escape),
             (.pinnedDetail, .escape),
             (.library, .escape),
             (.libraryDetail, .escape),
             (.welcome, .escape),
             (.settings, .escape):
            return .collapsed

        default:
            return nil
        }
    }
}
