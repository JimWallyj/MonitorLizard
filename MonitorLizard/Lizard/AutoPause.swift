//
//  AutoPause.swift
//  MonitorLizard
//
//  Phase 5 step 3: the lizard pauses by itself when it can't be seen or
//  shouldn't be using power, and carries on where it left off afterwards:
//  screen locked, screen saver, display asleep, Low Power Mode, or a
//  full-screen app in front. (Reduce Motion doesn't pause it: it falls asleep
//  instead and stays out; see LizardAnimator.)
//

import AppKit

enum AutoPauseReason: String, Sendable {
    case screenLocked, screenSaver, displayAsleep, lowPower, fullScreen

    var displayText: String {
        switch self {
        case .screenLocked:  "screen locked"
        case .screenSaver:   "screen saver"
        case .displayAsleep: "display asleep"
        case .lowPower:      "Low Power Mode"
        case .fullScreen:    "full-screen app in front"
        }
    }
}

/// Watches the system and reports the reason to pause (nil = none).
@MainActor
final class AutoPauseMonitor {

    private let onChange: (AutoPauseReason?) -> Void
    private var locked = false, screenSaver = false, displayAsleep = false, fullScreen = false
    private var last: AutoPauseReason?
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var timer: Timer?

    init(onChange: @escaping (AutoPauseReason?) -> Void) {
        self.onChange = onChange
        let distributed = DistributedNotificationCenter.default()
        watch(distributed, "com.apple.screenIsLocked") { $0.locked = true }
        watch(distributed, "com.apple.screenIsUnlocked") { $0.locked = false }
        watch(distributed, "com.apple.screensaver.didstart") { $0.screenSaver = true }
        watch(distributed, "com.apple.screensaver.didstop") { $0.screenSaver = false }
        let workspace = NSWorkspace.shared.notificationCenter
        watch(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.displayAsleep = true }
        watch(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.displayAsleep = false }
        watch(workspace, NSWorkspace.activeSpaceDidChangeNotification.rawValue) { $0.checkFullScreen() }
        watch(NotificationCenter.default, Notification.Name.NSProcessInfoPowerStateDidChange.rawValue) { _ in }
        // A full-screen app can come and go without a Space change notice reaching us; check now and then.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkFullScreen()
                self?.report()
            }
        }
        checkFullScreen()
        report()
    }

    isolated deinit {
        timer?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
    }

    private func watch(_ center: NotificationCenter, _ name: String, _ update: @escaping @MainActor @Sendable (AutoPauseMonitor) -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self)
                self.report()
            }
        }
        observers.append((center, token))
    }

    /// A normal app window covering the whole main screen (menu bar area included) = full screen.
    /// (A zoomed window stops below the menu bar, so it doesn't count.)
    private func checkFullScreen() {
        // Phase 6 step 4: each display has its own Spaces, so only a full-screen app on the lizard's
        // display counts.
        guard let screen = Displays.currentScreen,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { fullScreen = false; return }
        let size = screen.frame.size
        let origin = Displays.layout.quartzOrigin(of: Displays.id(of: screen))
        let own = ProcessInfo.processInfo.processIdentifier
        fullScreen = list.contains { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int32) != own,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = b["Width"], let h = b["Height"], let x = b["X"], let y = b["Y"] else { return false }
            return w >= size.width - 1 && h >= size.height - 1
                && abs(x - origin.x) < 2 && abs(y - origin.y) < 2
        }
    }

    private func report() {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let reason: AutoPauseReason? = locked ? .screenLocked
            : screenSaver ? .screenSaver
            : displayAsleep ? .displayAsleep
            : lowPower ? .lowPower
            : fullScreen ? .fullScreen
            : nil
        guard reason != last else { return }
        last = reason
        TestControls.log("Monitor Lizard: auto-pause \(reason?.displayText ?? "off")")
        onChange(reason)
    }
}
