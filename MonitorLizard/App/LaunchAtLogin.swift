//
//  LaunchAtLogin.swift
//  MonitorLizard
//
//  Phase 5 step 5: "Launch at login" using the system's login items (SMAppService).
//  The setting lives with macOS (System Settings → General → Login Items), not in UserDefaults.
//

import ServiceManagement

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// macOS has it listed but the user must allow it in System Settings.
    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Turns it on or off. Returns false if macOS refused.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            TestControls.log("Launch at login: \(error.localizedDescription)")
            return false
        }
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
