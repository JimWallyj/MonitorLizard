//
//  LizardCommands.swift
//  MonitorLizard
//
//  Menu bar menus for the app: a "Lizard" menu with Start / Pause / Stop.
//  Quit (⌘Q) is already provided in the Monitor Lizard menu by macOS.
//

import SwiftUI

struct LizardCommands: Commands {
    let controller: LizardController

    var body: some Commands {
        // The app has a single control window, so remove File > New Window.
        CommandGroup(replacing: .newItem) { }

        // Phase 5 step 5: About box with the model credit.
        CommandGroup(replacing: .appInfo) {
            Button("About Monitor Lizard") { AboutBox.show() }
        }

        // Phase 6 step 6: Help → Monitor Lizard Help opens the user manual.
        CommandGroup(replacing: .help) {
            Button("Monitor Lizard Help") { HelpPage.open() }
                .keyboardShortcut("?", modifiers: .command)
        }

        CommandMenu("Lizard") {
            Button(controller.startTitle) { controller.start() }
                .disabled(!controller.canStart)
            Button("Pause") { controller.pause() }
                .disabled(!controller.canPause)
            Button("Stop") { controller.stop() }
                .disabled(!controller.canStop)
        }
    }
}
