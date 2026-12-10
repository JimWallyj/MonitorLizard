//
//  LizardIntents.swift
//  MonitorLizard
//
//  Phase 5 step 4: Start, Pause and Stop as actions in the Shortcuts app, Spotlight and Siri.
//  They do exactly what the buttons do.
//

import AppIntents

nonisolated struct StartLizardIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Monitor Lizard"
    static let description = IntentDescription("Puts the lizard on your desktop, or resumes it if it's paused.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = LizardController.shared
        guard controller.canStart else { return .result(dialog: "The lizard is already out.") }
        controller.start()
        return .result(dialog: "The lizard is out.")
    }
}

nonisolated struct PauseLizardIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Monitor Lizard"
    static let description = IntentDescription("Freezes the lizard where it is. It stays on your desktop.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = LizardController.shared
        guard controller.canPause else { return .result(dialog: "The lizard isn't running.") }
        controller.pause()
        return .result(dialog: "The lizard is paused.")
    }
}

nonisolated struct StopLizardIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Monitor Lizard"
    static let description = IntentDescription("Takes the lizard off your desktop.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = LizardController.shared
        guard controller.canStop else { return .result(dialog: "The lizard is already stopped.") }
        controller.stop()
        return .result(dialog: "The lizard is stopped.")
    }
}

/// Ready-made shortcuts (no setup needed): they appear in the Shortcuts app and Spotlight,
/// and work with Siri.
nonisolated struct MonitorLizardShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartLizardIntent(),
                    phrases: ["Start \(.applicationName)", "Resume \(.applicationName)"],
                    shortTitle: "Start", systemImageName: "play.fill")
        AppShortcut(intent: PauseLizardIntent(),
                    phrases: ["Pause \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: StopLizardIntent(),
                    phrases: ["Stop \(.applicationName)"],
                    shortTitle: "Stop", systemImageName: "stop.fill")
    }
}
