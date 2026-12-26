//
//  MonitorLizardTests.swift
//  MonitorLizardTests
//
//  Created by Jim Walejko on 11/14/26.
//

import CoreGraphics
import Foundation
import Testing
@testable import MonitorLizard

/// Records what the controller asked the habitat to do, without opening windows.
@MainActor
final class FakeHabitat: HabitatPresenting {
    private(set) var calls: [String] = []
    func show() { calls.append("show") }
    func setPaused(_ paused: Bool) { calls.append(paused ? "pause" : "resume") }
    func hide() { calls.append("hide") }
}

@MainActor
struct LizardControllerTests {

    @Test func startsStopped() {
        let controller = LizardController(habitat: FakeHabitat())
        #expect(controller.state == .stopped)
        #expect(controller.canStart)
        #expect(!controller.canPause)
        #expect(!controller.canStop)
        #expect(controller.startTitle == "Start")
    }

    @Test func startRuns() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        #expect(controller.state == .running)
        #expect(!controller.canStart)
        #expect(controller.canPause)
        #expect(controller.canStop)
        #expect(habitat.calls == ["show"])
    }

    @Test func pauseThenResume() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        controller.pause()
        #expect(controller.state == .paused)
        #expect(controller.startTitle == "Resume")
        controller.start()
        #expect(controller.state == .running)
        #expect(habitat.calls == ["show", "pause", "resume"])
    }

    @Test func stopFromPaused() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        controller.pause()
        controller.stop()
        #expect(controller.state == .stopped)
        #expect(habitat.calls == ["show", "pause", "hide"])
    }

    @Test func pauseAndStopIgnoredWhenStopped() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.pause()
        #expect(controller.state == .stopped)
        controller.stop()
        #expect(controller.state == .stopped)
        #expect(habitat.calls.isEmpty)
    }

    @Test func restartAfterStopShowsAgain() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        controller.stop()
        controller.start()
        #expect(habitat.calls == ["show", "hide", "show"])
    }
}

/// Phase 5 step 3: automatic pausing.
@MainActor
struct AutoPauseTests {

    @Test func pausesAndResumesWithTheSystem() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        controller.setAutoPause(.lowPower)
        #expect(controller.isAutoPaused)
        #expect(controller.statusText == "Paused automatically: Low Power Mode")
        controller.setAutoPause(nil)
        #expect(!controller.isAutoPaused)
        #expect(habitat.calls == ["show", "pause", "resume"])
    }

    @Test func resumeOverridesUntilTheReasonChanges() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.start()
        controller.setAutoPause(.fullScreen)
        controller.start()                              // "Resume"
        #expect(!controller.isAutoPaused)
        controller.setAutoPause(.screenLocked)          // a new reason pauses again
        #expect(controller.isAutoPaused)
        #expect(habitat.calls == ["show", "pause", "resume", "pause"])
    }

    @Test func nothingHappensWhileStopped() {
        let habitat = FakeHabitat()
        let controller = LizardController(habitat: habitat)
        controller.setAutoPause(.screenSaver)
        #expect(habitat.calls.isEmpty)
        controller.start()                              // starts, then holds still
        #expect(habitat.calls == ["show", "pause"])
        #expect(controller.isAutoPaused)
    }
}

/// Phase 5 step 4: Shortcuts actions.
struct ShortcutsTests {

    @Test func offersStartPauseAndStop() {
        #expect(MonitorLizardShortcuts.appShortcuts.count == 4)
        #expect(String(localized: ResumeLizardIntent.title) == "Resume Monitor Lizard")
        #expect(String(localized: StartLizardIntent.title) == "Start Monitor Lizard")
        #expect(String(localized: PauseLizardIntent.title) == "Pause Monitor Lizard")
        #expect(String(localized: StopLizardIntent.title) == "Stop Monitor Lizard")
    }
}

/// Phase 5 step 5: About box.
struct AboutBoxTests {

    @Test func creditsTheModelAsAIGenerated() {
        #expect(AboutBox.modelCredit.contains("AI-generated"))
        #expect(AboutBox.modelCredit.contains("Blender"))
    }
}

/// Phase 6 step 4: multiple displays. The developer's layout: MacBook (menu bar) on the left,
/// a bigger monitor to its right, sitting higher.
struct DisplayLayoutTests {
    let macBook = DisplayLayout.Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    let monitor = DisplayLayout.Display(id: 2, frame: CGRect(x: 1512, y: 300, width: 2560, height: 1440))

    @Test func findsTheSharedStretchOfEdge() {
        let layout = DisplayLayout(displays: [macBook, monitor])
        #expect(layout.crossings(from: 1) == [.init(edge: .right, range: 0...682, to: 2)])
        #expect(layout.crossings(from: 2) == [.init(edge: .left, range: 758...1440, to: 1)])
        #expect(layout.sharedEdges(of: 1) == [.right])
    }

    @Test func carriesASpotAcross() {
        let layout = DisplayLayout(displays: [macBook, monitor])
        let off = layout.offset(from: 1, to: 2)
        // 100 pt down the MacBook's right edge is 858 pt down the monitor's left edge.
        #expect(CGPoint(x: 1512 + off.x, y: 100 + off.y) == CGPoint(x: 0, y: 858))
        #expect(layout.quartzOrigin(of: 2) == CGPoint(x: 1512, y: -758))
    }

    @Test func noCrossingWithoutATouchingEdge() {
        let apart = DisplayLayout.Display(id: 3, frame: CGRect(x: 1600, y: 0, width: 1920, height: 1080))
        let corner = DisplayLayout.Display(id: 4, frame: CGRect(x: 1512, y: 982, width: 1920, height: 1080))
        #expect(DisplayLayout(displays: [macBook, apart]).crossings(from: 1).isEmpty)
        #expect(DisplayLayout(displays: [macBook, corner]).crossings(from: 1).isEmpty)   // only a corner touches
        #expect(DisplayLayout(displays: [macBook]).crossings(from: 1).isEmpty)
    }
}


/// Phase 6 step 5 (QA): the lizard comes back as it was left.
@MainActor
struct LastStateTests {

    private func store() -> UserDefaults {
        let name = "LastStateTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func runningComesBackRunning() {
        let d = store()
        LizardController(habitat: FakeHabitat(), stateStore: d).start()
        let habitat = FakeHabitat()
        let again = LizardController(habitat: habitat, stateStore: d)
        again.restoreLastState()
        #expect(again.state == .running)
        #expect(habitat.calls == ["show"])
    }

    @Test func pausedComesBackPaused() {
        let d = store()
        let first = LizardController(habitat: FakeHabitat(), stateStore: d)
        first.start(); first.pause()
        let again = LizardController(habitat: FakeHabitat(), stateStore: d)
        again.restoreLastState()
        #expect(again.state == .paused)
    }

    @Test func stoppedOrNothingStaysStopped() {
        let d = store()
        let fresh = LizardController(habitat: FakeHabitat(), stateStore: d)
        fresh.restoreLastState()
        #expect(fresh.state == .stopped)
        fresh.start(); fresh.stop()
        let again = LizardController(habitat: FakeHabitat(), stateStore: d)
        again.restoreLastState()
        #expect(again.state == .stopped)
    }
}

/// Phase 6 step 6: the user manual ships inside the app.
@MainActor
struct HelpPageTests {
    @Test func helpPageIsBundled() {
        let url = HelpPage.url
        #expect(url != nil)
        if let url { #expect((try? String(contentsOf: url, encoding: .utf8))?.contains("Monitor Lizard Help") == true) }
    }
}
