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

/// Phase 6 step 5 (QA): its own action, so "Resume" finds it in Spotlight and Shortcuts.
nonisolated struct ResumeLizardIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Monitor Lizard"
    static let description = IntentDescription("Lets a paused lizard carry on (or puts it out if it's stopped).")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let controller = LizardController.shared
        guard controller.canStart else { return .result(dialog: "The lizard is already running.") }
        controller.start()
        return .result(dialog: "The lizard is on the move again.")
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
                    phrases: ["Start \(.applicationName)", "Start the lizard in \(.applicationName)",
                              "Let the lizard out in \(.applicationName)", "\(.applicationName) start"],
                    shortTitle: "Start", systemImageName: "play.fill")
        AppShortcut(intent: ResumeLizardIntent(),
                    phrases: ["Resume \(.applicationName)", "Resume the lizard in \(.applicationName)",
                              "\(.applicationName) resume"],
                    shortTitle: "Resume", systemImageName: "playpause.fill")
        AppShortcut(intent: PauseLizardIntent(),
                    phrases: ["Pause \(.applicationName)", "Pause the lizard in \(.applicationName)",
                              "Freeze the lizard in \(.applicationName)",
                              "\(.applicationName) pause"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: StopLizardIntent(),
                    phrases: ["Stop \(.applicationName)", "Stop the lizard in \(.applicationName)",
                              "Put the lizard away in \(.applicationName)", "\(.applicationName) stop"],
                    shortTitle: "Stop", systemImageName: "stop.fill")
    }
}
