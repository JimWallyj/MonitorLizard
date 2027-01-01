//
//  ChameleonModel.swift
//  MonitorLizard
//
//  Version 2 step 3b: the veiled chameleon (Resources/Chameleon.usdz, 40 bones),
//  standing still. Loads the model, lights it like the monitor lizard, and holds
//  a pose by turning bones. The walk comes later.
//

import AppKit
import Foundation
import RealityKit
import simd

/// How the chameleon stands (test control).
nonisolated enum ChameleonPose: String, CaseIterable, Identifiable, Sendable {
    case standing, straightTail, mouthOpen

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standing:     "Standing, tail curled"
        case .straightTail: "Tail straight"
        case .mouthOpen:    "Mouth open"
        }
    }

    /// Degrees to turn each bone (and everything beyond it) up or down. For the tail, minus is
    /// down; for the jaw, plus is down.
    var pitches: [String: Float] {
        var turns: [String: Float] = [:]
        if self != .straightTail {
            // The base lifts the tail clear of the ground; the rest winds into a spiral.
            for n in 1...18 {
                let degrees: Float = n <= 3 ? 7 : n <= 7 ? 1 : -20 - Float(n - 8) * 3.5
                turns[String(format: "Tail%02d", n)] = degrees
            }
        }
        if self == .mouthOpen { turns["Jaw"] = 28 }
        return turns
    }
}

final class ChameleonModel {

    /// Bones the chameleon needs besides the tail.
    static let neededBones = ["Pelvis", "Head", "Jaw", "Eye_L", "Eye_R", "Hand_L", "Hand_R", "Foot_L", "Foot_R"]

    /// Side of the square picture, in points, before the size setting.
    static let viewSize: CGFloat = 280
    private static let metersPerPoint: Float = 0.01
    /// Nose to curled tail is then about 120 pt, close to the monitor lizard's 131.
    private static let pointsPerUnit: Float = 205

    let root = Entity()
    let camera = PerspectiveCamera()
    private(set) var isReady = false

    private let carrier = Entity()
    private let sun = DirectionalLight()
    private let sky = Entity()
    private var model: ModelEntity?

    private var names: [String] = []
    private var parents: [Int?] = []
    private var order: [Int] = []                    // parents before children
    private var restLocal: [simd_float4x4] = []
    private var forward: SIMD3<Float> = [1, 0, 0]
    private var left: SIMD3<Float> = [0, 1, 0]
    private var up: SIMD3<Float> = [0, 0, 1]
    /// The ground under the middle of the body, in the model's own units.
    private var ground: SIMD3<Float> = .zero

    init() {
        // The same camera and light as the monitor lizard.
        let fieldOfView: Float = 20
        let visibleHeight = Float(Self.viewSize) * Self.metersPerPoint
        let distance = (visibleHeight / 2) / tan(fieldOfView / 2 * .pi / 180)
        camera.camera.fieldOfViewInDegrees = fieldOfView
        camera.camera.near = 0.1
        camera.camera.far = distance * 2
        camera.position = [0, 0, distance]
        root.addChild(camera)

        sun.look(at: .zero, from: [-3, 4, 6], relativeTo: nil)
        sun.light.intensity = LightingPreset.softSky.sunIntensity
        root.addChild(sun)
        sky.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        root.addChild(sky)
        root.addChild(carrier)
        carrier.isEnabled = false                    // shown after the first pose
    }

    // MARK: - Loading

    static func loadSkinned() async throws -> ModelEntity {
        let scene = try await Entity(named: "Chameleon", in: .main)
        guard let found = findSkinned(in: scene) else {
            throw RigError("Chameleon.usdz loaded, but no skinned model with joints was found in it")
        }
        return found
    }

    private static func findSkinned(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { return model }
        for child in entity.children {
            if let found = findSkinned(in: child) { return found }
        }
        return nil
    }

    /// "Pelvis/Spine1/Eye.L" → "Eye_L".
    static func shortName(_ path: String) -> String {
        (path.split(separator: "/").last.map(String.init) ?? path).replacingOccurrences(of: ".", with: "_")
    }

    func load() async throws {
        let skinned = try await Self.loadSkinned()
        try readSkeleton(of: skinned)
        skinned.removeFromParent()
        skinned.transform = .identity
        carrier.addChild(skinned)
        model = skinned
        if let image = SkyImage.make() {
            let environment = try await EnvironmentResource(equirectangular: image)
            var light = ImageBasedLightComponent(source: .single(environment))
            light.intensityExponent = LightingPreset.softSky.skyExponent ?? 0
            sky.components.set(light)
            carrier.components.set(ImageBasedLightReceiverComponent(imageBasedLight: sky))
        }
        isReady = true
    }

    private func readSkeleton(of skinned: ModelEntity) throws {
        let paths = skinned.jointNames
        let shortNames = paths.map(Self.shortName)
        for bone in Self.neededBones where !shortNames.contains(bone) {
            throw RigError("bone \(bone) not found; bones are: \(shortNames.joined(separator: ", "))")
        }
        let indexOfPath = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        names = shortNames
        parents = paths.map { path in
            path.lastIndex(of: "/").flatMap { indexOfPath[String(path[..<$0])] }
        }
        func depth(_ i: Int) -> Int { parents[i].map { depth($0) + 1 } ?? 0 }
        order = paths.indices.sorted { depth($0) < depth($1) }
        restLocal = skinned.jointTransforms.map { $0.matrix }

        // Which way he faces, from his own bones: the four wrists and ankles are level.
        var globals = restLocal
        for i in order {
            if let p = parents[i] { globals[i] = globals[p] * restLocal[i] }
        }
        func position(_ name: String) -> SIMD3<Float> {
            let c = globals[shortNames.firstIndex(of: name) ?? 0].columns.3
            return [c.x, c.y, c.z]
        }
        let handL = position("Hand_L"), handR = position("Hand_R")
        let footL = position("Foot_L"), footR = position("Foot_R")
        up = simd_normalize(simd_cross(handL + handR - footL - footR, handL + footL - handR - footR))
        let ahead = position("Head") - position("Pelvis")
        forward = simd_normalize(ahead - up * simd_dot(ahead, up))
        left = simd_cross(up, forward)
        // Measured from the model: the middle of the (curled) body is 0.07 ahead of the pelvis
        // joint, and the ground is 0.12 below it.
        ground = position("Pelvis") + forward * 0.07 - up * 0.12
    }

    // MARK: - Posing

    /// Where an eye looks: degrees toward the front, and degrees up.
    struct Gaze { var ahead: Float = 0, up: Float = 0 }

    /// - Parameter fromAbove: top view; otherwise side view, standing on a line 42 pt below the middle.
    func apply(_ pose: ChameleonPose, leftEye: Gaze, rightEye: Gaze, fromAbove: Bool) {
        guard let model else { return }
        let pitches = pose.pitches
        func turn(_ degrees: Float, _ axis: SIMD3<Float>) -> simd_quatf {
            simd_quatf(angle: degrees * .pi / 180, axis: axis)
        }
        var globals = restLocal
        var locals = model.jointTransforms
        guard locals.count == restLocal.count else { return }
        for i in order {
            let parent = parents[i].map { globals[$0] } ?? matrix_identity_float4x4
            var g = parent * restLocal[i]
            var rotation: simd_quatf?
            switch names[i] {
            case "Eye_L": rotation = turn(-leftEye.ahead, up) * turn(leftEye.up, forward)
            case "Eye_R": rotation = turn(rightEye.ahead, up) * turn(-rightEye.up, forward)
            default: rotation = pitches[names[i]].map { turn($0, left) }
            }
            if let rotation {                        // about the bone's own joint
                let place = g.columns.3
                g = simd_float4x4(rotation) * g
                g.columns.3 = place
            }
            globals[i] = g
            locals[i] = Transform(matrix: parent.inverse * g)
        }
        model.jointTransforms = locals

        // Nose to the right, back up; then turned for the view.
        let scale = Self.pointsPerUnit * Self.metersPerPoint
        let facing = simd_float3x3(rows: [forward, left, up])
        let view = fromAbove ? matrix_identity_float3x3
            : simd_float3x3(simd_quatf(angle: -.pi / 2 + 0.14, axis: [1, 0, 0]))     // seen 8° from above
        let turned = view * facing
        var place = -(turned * ground) * scale
        if !fromAbove { place.y -= 42 * Self.metersPerPoint }
        carrier.transform = Transform(scale: SIMD3(repeating: scale), rotation: simd_quatf(turned), translation: place)
        carrier.isEnabled = true
    }
}
