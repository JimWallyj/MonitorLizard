//
//  TestControls.swift
//  MonitorLizard
//
//  Phase 5 step 1: the developer test controls and console diagnostics are
//  hidden in the finished app. ⌥⇧⌘L in the control window shows or hides
//  them. While hidden, every test setting is back at its chosen default and
//  the console stays quiet.
//

import Foundation

nonisolated enum TestControls {

    static let visibleKey = "lizardTestControls"

    static var isVisible: Bool { UserDefaults.standard.bool(forKey: visibleKey) }

    /// Prints a diagnostic line only while the test controls are showing.
    static func log(_ message: @autoclosure () -> String) {
        if isVisible { print(message()) }
    }

    /// Every test setting back to what was chosen during development. (On the main actor: some
    /// of the keys belong to main-actor types.)
    @MainActor static func resetToDefaults() {
        let d = UserDefaults.standard
        d.set(RendererKind.realModel.rawValue, forKey: RendererKind.storageKey)
        d.set("auto", forKey: LizardView.storageKey)
        d.set(false, forKey: LizardView.forceLookKey)
        d.set(false, forKey: WindowScanner.followEdgesKey)
        d.set(false, forKey: Displays.preferCrossKey)
        d.set(PerformancePreset.lowFPS.rawValue, forKey: PerformancePreset.storageKey)
        d.set(LightingPreset.softSky.rawValue, forKey: LightingPreset.storageKey)
        d.set(ShadowPreset.darker.rawValue, forKey: ShadowPreset.storageKey)
        d.set(BreathingPreset.normal.rawValue, forKey: BreathingPreset.storageKey)
        d.set(false, forKey: WanderSimulation.longRestsKey)
        d.set(true, forKey: LizardAnimator.naturalWalkKey)
        d.set(false, forKey: LizardAnimator.halfSpeedKey)
        d.set(false, forKey: LizardAnimator.preferSidesKey)
        d.set(false, forKey: BehaviourBrain.fastKey)
        d.set("normal", forKey: RestBehaviour.testKey)
        d.set(ChameleonPose.standing.rawValue, forKey: ChameleonHabitat.poseKey)       // version 2
        d.set(false, forKey: ChameleonHabitat.fromAboveKey)
        d.set(SkinFilter.defaultAmount, forKey: ChameleonHabitat.seeThroughKey)
    }
}
