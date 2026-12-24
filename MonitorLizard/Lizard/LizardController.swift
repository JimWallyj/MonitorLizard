//
//  LizardController.swift
//  MonitorLizard
//
//  Owns the lizard's run state. The control window, menu bar item, Lizard
//  menu and (in Phase 5) Siri all go through this one object.
//

import Foundation
import Observation

/// The lizard's overall run state.
enum LizardState: String, Sendable {
    case stopped
    case running
    case paused

    var displayName: String {
        switch self {
        case .stopped: "Stopped"
        case .running: "Running"
        case .paused:  "Paused"
        }
    }

    /// SF Symbol shown next to the state in the control window.
    var symbolName: String {
        switch self {
        case .stopped: "stop.circle.fill"
        case .running: "play.circle.fill"
        case .paused:  "pause.circle.fill"
        }
    }
}

@MainActor
@Observable
final class LizardController {

    private(set) var state: LizardState = .stopped {
        didSet { stateStore?.set(state.rawValue, forKey: Self.lastStateKey) }
    }

    /// Phase 5 step 4: the app's one controller, shared with the Shortcuts actions.
    static let shared = LizardController(watchSystem: true, stateStore: .standard)

    /// Phase 6 step 5 (QA): the state the lizard was last left in (running, paused or stopped), so
    /// it comes back the same way after quitting, logging out or restarting.
    nonisolated static let lastStateKey = "lizardLastState"
    private let stateStore: UserDefaults?

    private let habitat: any HabitatPresenting
    private var monitor: AutoPauseMonitor?

    /// Phase 5 step 3: why the system wants the lizard paused right now (nil = no reason).
    private(set) var autoPauseReason: AutoPauseReason?
    /// A reason the user chose to override by pressing Resume (until the reason changes).
    private var overridden: AutoPauseReason?

    /// - Parameter watchSystem: watch for lock, screen saver, display sleep, Low Power Mode and
    ///   full-screen apps (the app; tests leave it off).
    /// - Parameter stateStore: where to remember the state between launches (the app; tests
    ///   leave it off or give their own).
    init(habitat: any HabitatPresenting = HabitatController(), watchSystem: Bool = false,
         stateStore: UserDefaults? = nil) {
        self.habitat = habitat
        self.stateStore = stateStore
        if watchSystem {
            monitor = AutoPauseMonitor { [weak self] reason in self?.setAutoPause(reason) }
        }
    }

    /// At launch: put the lizard back as it was left (out, paused, or stopped).
    func restoreLastState() {
        guard let stored = stateStore?.string(forKey: Self.lastStateKey),
              let last = LizardState(rawValue: stored) else { return }
        switch last {
        case .stopped: break
        case .running: start()
        case .paused:  start(); pause()
        }
    }

    /// Running, but held still by the system (Phase 5 step 3).
    var isAutoPaused: Bool { state == .running && autoPauseReason != nil && overridden != autoPauseReason }

    var canStart: Bool { state != .running || isAutoPaused }
    var canPause: Bool { state == .running && !isAutoPaused }
    var canStop:  Bool { state != .stopped }

    /// "Resume" reads better than "Start" when the lizard is only paused.
    var startTitle: String { state == .paused || isAutoPaused ? "Resume" : "Start" }

    /// What the control window and menu show.
    var statusText: String {
        if isAutoPaused, let reason = autoPauseReason { return "Paused automatically: \(reason.displayText)" }
        return state.displayName
    }
    var statusSymbol: String { isAutoPaused ? "pause.circle" : state.symbolName }

    /// Phase 5 step 3: the system's reason to pause changed.
    func setAutoPause(_ reason: AutoPauseReason?) {
        let wasHeld = isAutoPaused
        autoPauseReason = reason
        if overridden != reason { overridden = nil }
        if state == .running, wasHeld != isAutoPaused { habitat.setPaused(isAutoPaused) }
    }

    /// Start the lizard, or resume it if paused (by you, or automatically: Resume overrides the
    /// automatic pause until its reason changes).
    func start() {
        guard canStart else { return }
        if isAutoPaused {
            overridden = autoPauseReason
            habitat.setPaused(false)
            return
        }
        if state == .paused {
            overridden = autoPauseReason
            habitat.setPaused(false)
        } else {
            habitat.show()
            if isAutoPausedAfterStart { habitat.setPaused(true) }
        }
        state = .running
    }

    /// Starting while the system already wants it paused: it appears, then holds still.
    private var isAutoPausedAfterStart: Bool { autoPauseReason != nil && overridden != autoPauseReason }

    /// Freeze the lizard where it is; it stays visible.
    func pause() {
        guard canPause else { return }
        habitat.setPaused(true)
        state = .paused
    }

    /// Remove the lizard from the screen.
    func stop() {
        guard canStop else { return }
        habitat.hide()
        state = .stopped
    }
}
