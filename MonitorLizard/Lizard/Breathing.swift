//
//  Breathing.swift
//  MonitorLizard
//
//  Phase 2 step 4: breathing and throat (gular) pumping while the lizard rests.
//
//  • Breathing: a slow cycle (in, out, then a pause), so a resting lizard's
//    ribs swell and relax. It fades out while walking: monitors breathe
//    poorly on the move and catch up when they stop.
//  • The throat swells with each breath, in step with the ribs (round 4, 2026-12-03:
//    the separate quick throat bursts were dropped).
//
//  The renderer draws breathing-only frames at about 5 fps, and 10 fps during
//  a throat burst, so a resting lizard stays cheap.
//

import CoreGraphics
import Foundation

nonisolated enum BreathingPreset: String, CaseIterable, Identifiable, Sendable {
    case off, normal, strong, diagnostic

    static let storageKey = "breathingPreset"
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off:    "A: Off"
        case .normal: "B: Visible (3×)"
        case .strong: "C: Strong (4.5×)"
        case .diagnostic: "D: Diagnostic (6×)"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .off: 0
        // Round 3 (2026-11-22): the first "natural" (1×) couldn't be seen at this size;
        // the 6× diagnostic showed the chest widening, so the method works.
        case .normal: 3
        case .strong: 4.5
        case .diagnostic: 6
        }
    }

    static var current: BreathingPreset {
        BreathingPreset(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .normal
    }
}

nonisolated struct Breathing {

    // Phase 4 step 2 round 4 (developer, 2026-12-03): steady breathing at a natural pace, with
    // no long stops, and the throat swelling together with the ribs. (The separate quick
    // throat bursts read as rapid, out-of-step breaths and are gone.)
    struct Config {
        var inhaleTime = 1.6                  // seconds
        var exhaleTime = 2.0
        var pauseRange = 0.2...0.6            // brief rest between breaths (~15 breaths a minute)
        var throatShare: CGFloat = 0.6        // the throat swells this much with each breath
    }

    /// Ribs: 0 = breathed out, 1 = full breath in.
    private(set) var chest: CGFloat = 0
    /// Throat: 0 = relaxed, 1 = fully puffed. Moves with the ribs.
    private(set) var throat: CGFloat = 0

    let config: Config
    private enum Phase { case inhale, exhale, pause }
    private var phase = Phase.pause
    private var timer: Double = 0.3          // time left in the current phase
    private var rng: SeededRandom

    init(config: Config = Config(), seed: UInt64 = .random(in: .min ... .max)) {
        self.config = config
        rng = SeededRandom(seed: seed)
    }

    /// Kept for the renderer's draw rate: no separate throat bursts any more.
    var isThroatActive: Bool { false }

    /// `asleep` (Phase 4 step 3): slower, deeper breaths, about 8 a minute.
    mutating func update(isResting: Bool, asleep: Bool = false, deltaTime rawDelta: Double) {
        let dt = min(max(rawDelta, 0), 0.1)
        let slow = asleep ? 1.8 : 1.0

        guard isResting else {
            // Hold the breath while walking; ease the ribs and throat back.
            chest = max(chest - CGFloat(dt * 2), 0)
            throat = chest * config.throatShare
            phase = .pause
            timer = 0.3
            return
        }

        // Breath cycle.
        timer -= dt
        if timer <= 0 {
            switch phase {
            case .pause:  phase = .inhale; timer = config.inhaleTime * slow
            case .inhale: phase = .exhale; timer = config.exhaleTime * slow
            case .exhale: phase = .pause;  timer = Double.random(in: config.pauseRange, using: &rng) * slow
            }
        }
        switch phase {
        case .inhale:
            let u = 1 - timer / (config.inhaleTime * slow)
            chest = max(chest, CGFloat(Self.smooth(u)))   // never drops while breathing in
        case .exhale:
            let u = 1 - timer / (config.exhaleTime * slow)
            chest = min(chest, CGFloat(1 - Self.smooth(u)))
        case .pause:
            chest = 0
        }
        throat = chest * config.throatShare
    }

    private static func smooth(_ u: Double) -> Double {
        let x = min(max(u, 0), 1)
        return x * x * (3 - 2 * x)
    }
}
