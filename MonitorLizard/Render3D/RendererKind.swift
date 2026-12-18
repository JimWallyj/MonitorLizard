//
//  RendererKind.swift
//  MonitorLizard
//
//  Phase 1 step 2 test switch: which drawing method the habitat uses.
//  Phase 6 step 3: only the real lizard remains (the test renderers were removed);
//  kept as a type so a stored old choice falls back to it.
//

enum RendererKind: String, CaseIterable, Identifiable {
    case realModel

    static let storageKey = "rendererKind"

    var id: String { rawValue }

    var displayName: String { "3D Real lizard" }
}
