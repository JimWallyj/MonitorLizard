//
//  AppDelegate.swift
//  MonitorLizard
//
//  App-level behaviour. Phase 5 step 1: the app lives in the menu bar
//  (LSUIElement), with an optional Dock icon ("Show in Dock"), and ⌥⇧⌘L
//  shows or hides the test controls.
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    nonisolated static let showInDockKey = "lizardShowInDock"

    private var keyMonitor: Any?
    private var defaultsObserver: (any NSObjectProtocol)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Phase 6 step 3 (release): the test controls always start hidden, with every test
        // setting at its default. ⌥⇧⌘L still shows them.
        UserDefaults.standard.set(false, forKey: TestControls.visibleKey)
        TestControls.resetToDefaults()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyDockSetting()
        // Phase 6 step 5 (QA): the lizard comes back as it was left, also after a login or restart.
        LizardController.shared.restoreLastState()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyDockSetting() }
        }
        // ⌥⇧⌘L (while one of the app's windows is in front): show or hide the test controls.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == [.option, .shift, .command], event.keyCode == 37 else { return event }   // 37 = L
            let show = !TestControls.isVisible
            UserDefaults.standard.set(show, forKey: TestControls.visibleKey)
            if !show { TestControls.resetToDefaults() }
            return nil
        }
    }

    /// Menu bar only, or with a Dock icon (and ⌘-Tab) when "Show in Dock" is on.
    private func applyDockSetting() {
        let show = UserDefaults.standard.bool(forKey: Self.showInDockKey)
        let wanted: NSApplication.ActivationPolicy = show ? .regular : .accessory
        guard NSApp.activationPolicy() != wanted else { return }
        NSApp.setActivationPolicy(wanted)
        // Keep the control window in front after the switch.
        NSApp.activate()
    }

    /// Keep running when the control window is closed, so the lizard stays on
    /// screen. The menu bar item can reopen the control window at any time.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
