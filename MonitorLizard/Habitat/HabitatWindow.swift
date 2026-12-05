//
//  HabitatWindow.swift
//  MonitorLizard
//
//  The lizard's see-through "habitat": a borderless, transparent window that
//  covers the screen just above the desktop icons and below every app window.
//  It ignores the mouse, never takes focus, and appears on every Space.
//  Phase 4 step 4: while the pointer is over a resting lizard it takes clicks
//  (click-to-wake). It's a non-activating panel, so a click on the lizard
//  doesn't bring the app forward.
//

import AppKit

final class HabitatWindow: NSPanel {

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    static func make(for screen: NSScreen, content: NSView) -> HabitatWindow {
        let window = HabitatWindow(contentRect: screen.frame,
                                   styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered,
                                   defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true            // every click passes through
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isExcludedFromWindowsMenu = true
        window.animationBehavior = .none
        window.contentView = content
        window.setFrame(screen.frame, display: false)
        return window
    }
}
