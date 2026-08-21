import XCTest
import SwiftUI
@testable import Perch

/// The settings surface and the three preferences it exposes.
///
/// The rule these tests exist to hold: **every default is today's behaviour.** A
/// preference that changes the app for someone who never opened Settings is a
/// regression shipped as a feature.
final class SettingsTests: XCTestCase {
    @MainActor
    private func tempPrefs() -> (Prefs, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-settings-\(UUID().uuidString).json")
        return (Prefs(url: url), url)
    }

    // MARK: Defaults and persistence

    @MainActor
    func testDefaultsAreTodaysBehaviour() {
        let (prefs, url) = tempPrefs()
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(prefs.showEyes, "the face is part of what Perch is")
        XCTAssertEqual(prefs.appearance, .solid)
        XCTAssertFalse(prefs.hideUntilHover, "a rail nobody asked to hide must stay put")
    }

    @MainActor
    func testEachSettingRoundTripsThroughDisk() {
        let (prefs, url) = tempPrefs()
        defer { try? FileManager.default.removeItem(at: url) }
        prefs.setShowEyes(false)
        prefs.setAppearance(.glass)
        prefs.setHideUntilHover(true)

        let reloaded = Prefs(url: url)
        XCTAssertFalse(reloaded.showEyes)
        XCTAssertEqual(reloaded.appearance, .glass)
        XCTAssertTrue(reloaded.hideUntilHover)
    }

    /// A v4 file (or any older one) predates these keys entirely. It must load, and
    /// it must land on the old behaviour rather than on Swift's zero values.
    @MainActor
    func testPreV5FileKeepsTheOldBehaviour() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-v4-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try #"{"v":4,"icons":{},"aliases":{},"pinnedSessionIDs":[],"hasSeenWelcome":true}"#
            .write(to: url, atomically: true, encoding: .utf8)

        let prefs = Prefs(url: url)
        XCTAssertTrue(prefs.showEyes, "an existing install must not lose its face")
        XCTAssertEqual(prefs.appearance, .solid)
        XCTAssertFalse(prefs.hideUntilHover)
        XCTAssertFalse(prefs.shouldShowWelcome, "and must not be re-greeted")
    }

    // MARK: The eyes are geometry, not just a hidden view

    func testEyesOffShortensTheCollapsedRailByExactlyTheFaceRow() {
        for n in 0...12 {
            let withEyes = IslandMetrics.collapsedHeight(slotCount: n, showEyes: true)
            let without = IslandMetrics.collapsedHeight(slotCount: n, showEyes: false)
            XCTAssertEqual(withEyes - without, IslandMetrics.eyeH + IslandMetrics.eyeGap,
                           accuracy: 0.01,
                           "the row AND its gap must go, or the rail keeps a dead band (n=\(n))")
        }
    }

    func testEyesOffStaysWeldedAndOnScreen() {
        let screens = [CGRect(x: 0, y: 74, width: 1728, height: 1006),
                       CGRect(x: 0, y: 74, width: 1470, height: 845)]
        for screen in screens {
            for n in 0...20 {
                let l = IslandLayout(visible: screen, slotCount: n, showEyes: false)
                XCTAssertEqual(l.collapsedRect.maxX, screen.maxX, accuracy: 0.01,
                               "eyeless rail left the bezel (n=\(n))")
                XCTAssertGreaterThanOrEqual(l.expandedRect.minY, screen.minY - 0.01,
                                            "eyeless rail hangs off the screen (n=\(n))")
                XCTAssertEqual(l.collapsedRect.maxY, l.expandedRect.maxY, accuracy: 0.01,
                               "hover moved the anchor with the eyes off (n=\(n))")
            }
        }
    }

    /// The face's cost is three timers. Turning it off must actually stop them, which
    /// is observable through the model returning to rest.
    @MainActor
    func testStoppingTheEyeModelReturnsItToRest() {
        let eyes = EyeModel()
        eyes.start()
        eyes.pupilOffset = CGSize(width: -2, height: 1)
        eyes.happy = true
        eyes.stop()
        XCTAssertEqual(eyes.pupilOffset, .zero)
        XCTAssertEqual(eyes.lidScale, 1)
        XCTAssertFalse(eyes.happy)
        eyes.stop()   // idempotent: a second toggle must not trap
    }

    // MARK: The surface itself

    @MainActor
    func testSettingsFitsTheIslandOnTheSmallestSupportedDisplay() {
        let needed = SurfaceMeasure.settingsIslandHeight()
        XCTAssertGreaterThan(needed, IslandMetrics.minSurfaceHeight,
                             "a measurement this small means the view rendered empty")
        // 13in MacBook Air, default scaled, menu bar and Dock removed.
        let smallest = CGRect(x: 0, y: 74, width: 1470, height: 845)
        for n in 0...6 {
            let l = IslandLayout(visible: smallest, slotCount: n,
                                 surface: .settings, contentHeight: needed)
            XCTAssertFalse(l.isHeightLimitedByScreen,
                           "Settings (\(needed)pt) must fit a 13in Air whole; it has "
                           + "\(l.maxSurfaceHeight)pt")
            XCTAssertEqual(l.expandedHeight, needed, accuracy: 0.01)
        }
    }

    @MainActor
    func testSettingsIsAnExplicitSurfaceLikeTheGreeting() {
        XCTAssertTrue(IslandSurface.settings.isExplicit,
                      "hover must never size or dismiss Settings mid-change")
        XCTAssertTrue(PerchInteractionCoordinator.State.settings.isPinned)
        XCTAssertNil(PerchInteractionCoordinator.State.settings.selectedSessionID)
    }

    // MARK: Navigation

    func testSettingsIsReachableFromAnywhereAndLeavesCleanly() {
        let states: [PerchInteractionCoordinator.State] = [
            .collapsed, .transientOverview, .pinnedOverview, .pinnedDetail("s"),
            .library, .welcome, .settings,
        ]
        for state in states {
            XCTAssertEqual(PerchInteractionCoordinator.nextState(from: state,
                                                                event: .showSettings),
                           .settings, "unreachable from \(state)")
        }
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings, event: .escape),
                       .collapsed)
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings, event: .collapse),
                       .collapsed)
        // Hover may not disturb it, in either direction.
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings,
                                                            event: .hoverLeft), .settings)
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings,
                                                            event: .hoverEntered), .settings)
        // The tour is reachable from Settings, and a cube click still wins.
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings,
                                                            event: .showWelcome), .welcome)
        XCTAssertEqual(PerchInteractionCoordinator.nextState(from: .settings,
                                                            event: .select("s")),
                       .pinnedDetail("s"))
    }

    // MARK: Copy

    @MainActor
    func testSettingsCopyExplainsTheConsequenceNotJustTheName() {
        // Each detail line has to say what actually changes — "Eyes" alone does not
        // tell you the rail gets shorter, which is the surprising part.
        for detail in [SettingsCopy.eyesDetail, SettingsCopy.appearanceDetail,
                       SettingsCopy.hideDetail] {
            XCTAssertGreaterThan(detail.count, 40, "too terse to be useful: \(detail)")
            XCTAssertLessThanOrEqual(detail.count, 160, "too long for the column: \(detail)")
        }
        XCTAssertEqual(Prefs.Appearance.allCases.map(SettingsCopy.name(for:)),
                       ["Solid", "Glass"])
    }
}

/// Quitting, which is not just terminating.
///
/// The LaunchAgent has KeepAlive: true, so a plain `NSApp.terminate` gets the process
/// restarted within a second — the reason "no Quit" sat open in the roadmap. Quit
/// unloads the service first, and the UI says so, because the app is not packaged and
/// there is no icon to bring it back.
final class QuitTests: XCTestCase {
    func testItTargetsThisUsersServiceNotAGlobalOne() {
        XCTAssertEqual(Quit.serviceLabel, "com.perch.app")
        XCTAssertEqual(Quit.serviceTarget, "gui/\(getuid())/com.perch.app",
                       "a system-domain target would need root and would be wrong anyway")
    }

    @MainActor
    func testTheCopySaysTheConsequence() {
        // Not decoration: without it, the user quits and Perch never comes back, and
        // nothing on screen ever told them why.
        XCTAssertTrue(SettingsCopy.quitDetail.contains("perch-dev run"),
                      "must name how to start it again")
        XCTAssertTrue(SettingsCopy.quitDetail.lowercased().contains("not come back"),
                      "must say it will not restart itself")
    }

    /// Quit is on the Settings surface, so the surface has to still fit after gaining
    /// it — the one thing that could quietly break by adding a row.
    @MainActor
    func testSettingsStillFitsTheSmallestSupportedDisplayWithQuit() {
        let needed = SurfaceMeasure.settingsIslandHeight()
        let smallest = CGRect(x: 0, y: 74, width: 1470, height: 845)
        let l = IslandLayout(visible: smallest, slotCount: 3, surface: .settings,
                             contentHeight: needed)
        XCTAssertFalse(l.isHeightLimitedByScreen,
                       "Settings is \(needed)pt and the 13in Air has \(l.maxSurfaceHeight)pt")
    }
}
