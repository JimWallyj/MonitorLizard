//
//  Displays.swift
//  MonitorLizard
//
//  Phase 6 step 4: the Displays setting and the display the lizard is on now.
//

import AppKit

enum Displays {
    /// "all" (default) or "main".
    nonisolated static let modeKey = "lizardDisplays"
    /// Test switch: always cross to another display when leaving the wallpaper (if there is one).
    nonisolated static let preferCrossKey = "lizardPreferCross"
    /// About 1 time in 5, leaving the wallpaper means going to another display instead.
    nonisolated static let crossChance = 0.2

    static var allowsAll: Bool {
        (UserDefaults.standard.string(forKey: modeKey) ?? "all") != "main"
    }

    /// The display the lizard is on (set by the habitat); nil = the main display.
    static var currentID: UInt32?

    static func id(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func screen(_ id: UInt32) -> NSScreen? {
        NSScreen.screens.first { Self.id(of: $0) == id }
    }

    /// The screen the lizard is on now (the main display if unknown).
    static var currentScreen: NSScreen? {
        currentID.flatMap(screen) ?? NSScreen.screens.first
    }

    static var layout: DisplayLayout {
        DisplayLayout(displays: NSScreen.screens.map { .init(id: id(of: $0), frame: $0.frame) })
    }
}
