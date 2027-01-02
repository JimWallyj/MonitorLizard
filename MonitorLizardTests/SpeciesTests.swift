//
//  SpeciesTests.swift
//  MonitorLizardTests
//
//  Version 2 step 4: choosing between the monitor lizard and the chameleon.
//

import Foundation
import Testing
@testable import MonitorLizard

@MainActor
struct SpeciesTests {

    /// The chosen animal, for a test (instead of the app's own setting).
    @MainActor final class Choice { var species = Species.monitor }

    private func make() -> (SpeciesHabitat, FakeHabitat, FakeHabitat, Choice) {
        let monitor = FakeHabitat(), chameleon = FakeHabitat(), choice = Choice()
        let habitat = SpeciesHabitat(monitor: monitor, chameleon: chameleon, settleTime: .milliseconds(10),
                                     chosen: { choice.species })
        return (habitat, monitor, chameleon, choice)
    }

    @Test func onlyTheChosenOneComesOut() {
        let (habitat, monitor, chameleon, choice) = make()
        choice.species = .chameleon
        habitat.show()
        habitat.setPaused(true)
        habitat.setPaused(false)
        habitat.hide()
        #expect(chameleon.calls == ["show", "pause", "resume", "hide"])
        #expect(monitor.calls.isEmpty)
    }

    @Test func changingTheChoiceSwapsThem() {
        let (habitat, monitor, chameleon, choice) = make()
        choice.species = .chameleon
        habitat.choiceChanged()                      // nobody is out: nothing happens
        #expect(monitor.calls.isEmpty && chameleon.calls.isEmpty)
        choice.species = .monitor
        habitat.show()
        choice.species = .chameleon
        habitat.choiceChanged()
        habitat.choiceChanged()                      // already swapped
        #expect(monitor.calls == ["show", "hide"])
        #expect(chameleon.calls == ["show"])
        #expect(habitat.out == .chameleon)
    }

    @Test func swappingWhilePausedStaysPaused() async throws {
        let (habitat, _, chameleon, choice) = make()
        habitat.show()
        habitat.setPaused(true)
        choice.species = .chameleon
        habitat.choiceChanged()
        for _ in 0..<100 where chameleon.calls.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(chameleon.calls == ["show", "pause"])
    }
}
