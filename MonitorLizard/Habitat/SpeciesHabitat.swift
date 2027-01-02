//
//  SpeciesHabitat.swift
//  MonitorLizard
//
//  Version 2 step 4: stands between the Start / Pause / Stop buttons and the two
//  animals. It passes each request on to the chosen one, and swaps them over
//  when the choice changes while one is out.
//

import Foundation

final class SpeciesHabitat: HabitatPresenting {

    private let monitor: any HabitatPresenting
    private let chameleon: any HabitatPresenting
    private let chosen: () -> Species
    /// How long a newcomer gets to appear before it's held still (when swapping while paused).
    private let settleTime: Duration

    /// Which animal is on the desktop now (nil = none).
    private(set) var out: Species?
    private var isPaused = false
    private var observer: (any NSObjectProtocol)?

    init(monitor: any HabitatPresenting = HabitatController(),
         chameleon: any HabitatPresenting = ChameleonHabitat.shared,
         settleTime: Duration = .seconds(2),
         chosen: @escaping () -> Species = { Species.current }) {
        self.monitor = monitor
        self.chameleon = chameleon
        self.settleTime = settleTime
        self.chosen = chosen
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.choiceChanged() }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func show() {
        let species = chosen()
        if let out, out != species { habitat(for: out).hide() }
        out = species
        isPaused = false
        habitat(for: species).show()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if let out { habitat(for: out).setPaused(paused) }
    }

    func hide() {
        if let out { habitat(for: out).hide() }
        out = nil
        isPaused = false
    }

    /// The choice may have changed: if an animal is out and it's the wrong one, swap them.
    func choiceChanged() {
        let species = chosen()
        guard let out, out != species else { return }
        let wasPaused = isPaused
        show()
        guard wasPaused else { return }
        isPaused = true
        Task { [weak self, settleTime] in
            try? await Task.sleep(for: settleTime)
            guard let self, self.isPaused, self.out == species else { return }
            self.habitat(for: species).setPaused(true)
        }
    }

    private func habitat(for species: Species) -> any HabitatPresenting {
        switch species {
        case .monitor:   monitor
        case .chameleon: chameleon
        }
    }
}
