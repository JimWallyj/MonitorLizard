//
//  Species.swift
//  MonitorLizard
//
//  Version 2 step 4: which animal is on the desktop. One at a time.
//

import Foundation

nonisolated enum Species: String, CaseIterable, Identifiable, Sendable {
    case monitor, chameleon

    static let storageKey = "lizardSpecies"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .monitor:   "Monitor lizard"
        case .chameleon: "Chameleon"
        }
    }

    /// The chosen one (the monitor lizard unless told otherwise).
    static var current: Species {
        Species(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .monitor
    }
}
