//
//  HelpPage.swift
//  MonitorLizard
//
//  Phase 6 step 6: the user manual, one HTML page bundled with the app
//  (Resources/Help/MonitorLizardHelp.html), opened in the default browser.
//

import AppKit

enum HelpPage {
    static var url: URL? {
        Bundle.main.url(forResource: "MonitorLizardHelp", withExtension: "html")
    }

    static func open() {
        guard let url else {
            TestControls.log("Monitor Lizard: help page missing from the app bundle")
            return
        }
        NSWorkspace.shared.open(url)
    }
}
