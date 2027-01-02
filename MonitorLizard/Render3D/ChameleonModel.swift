//
//  ChameleonModel.swift
//  MonitorLizard
//
//  Version 2: the veiled chameleon (Resources/Chameleon.usdz, 40 bones). Loads the
//  model, lights it like the monitor lizard, and poses it: standing still (step 3b)
//  or walking, with each leg reaching for its foot on the ground (step 5a).
//

import AppKit
import Foundation
import RealityKit
import simd

/// What the chameleon does (test control): walks, or stands still in a pose.
nonisolated enum ChameleonPose: String, CaseIterable, Identifiable, Sendable {
    case walking, standing, straightTail, mouthOpen

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .walking:      "Walking"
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
                // (Walking, he crouches, so the tail is carried a little higher.)
                let degrees: Float = n <= 3 ? (self == .walking ? 9.5 : 7) : n <= 7 ? 1 : -20 - Float(n - 8) * 3.5
                turns[String(format: "Tail%02d", n)] = degrees
            }
        }
        if self == .mouthOpen { turns["Jaw"] = 28 }
        return turns
    }
}

final class ChameleonModel {

    /// Bones the chameleon needs besides the tail.
    static let neededBones = ["Pelvis", "Spine1", "Spine2", "Spine3", "Neck1", "Neck2", "Head", "Jaw", "Eye_L", "Eye_R"]
        + legBones.flatMap { $0 }
    private static let legBones = [["UpperArm_L", "Forearm_L", "Hand_L"], ["UpperArm_R", "Forearm_R", "Hand_R"],
                                   ["Thigh_L", "Shin_L", "Foot_L"], ["Thigh_R", "Shin_R", "Foot_R"]]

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
    /// The ground under the middle of the body (between shoulders and hips), in the model's own units.
    private var ground: SIMD3<Float> = .zero
    private var restGlobal: [simd_float4x4] = []
    /// Step 5a: the three joints of each leg, in `ChameleonGait.Leg` order.
    private var legs: [(root: Int, middle: Int, end: Int)] = []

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
        // Measured from the model: halfway between shoulders and hips is 0.12 ahead of the pelvis
        // joint, and the ground is 0.12 below it.
        ground = position("Pelvis") + forward * 0.12 - up * 0.12
        restGlobal = globals
        legs = Self.legBones.map { bones in
            let i = bones.map { shortNames.firstIndex(of: $0) ?? 0 }
            return (i[0], i[1], i[2])
        }
    }

    // MARK: - Posing

    /// Where an eye looks: degrees toward the front, and degrees up.
    struct Gaze { var ahead: Float = 0, up: Float = 0 }

    /// The ground line, this far below the middle of the picture (points at 100% size).
    static let groundBelowMiddle: CGFloat = 42

    /// - Parameter stance: where his feet and body are, when walking; nil = standing in `pose`.
    /// - Parameter heading: which way his hips face: 0 = right, π = left (radians, anticlockwise from above).
    /// - Parameter fromAbove: top view; otherwise side view.
    func apply(_ pose: ChameleonPose, stance: ChameleonStance?, heading: Double,
               leftEye: Gaze, rightEye: Gaze, fromAbove: Bool) {
        guard let model else { return }
        let pitches = pose.pitches
        func turn(_ degrees: Float, _ axis: SIMD3<Float>) -> simd_quatf {
            simd_quatf(angle: degrees * .pi / 180, axis: axis)
        }
        let sway = Float(stance?.sway ?? 0)
        // Turning round, the back and neck share the bend from hips to shoulders to head, and the
        // front of the tail the bend behind them.
        let degrees: Float = 180 / .pi
        let backBend = Float(stance?.shoulders ?? 0) * degrees / 3
        let neckBend = Float((stance?.head ?? 0) - (stance?.shoulders ?? 0)) * degrees / 3
        let tailBend = Float(stance?.tail ?? 0) * degrees / 7
        let hips = stance == nil ? simd_quatf(angle: 0, axis: up) : turn(3 * sway, forward)
        // Each tail bone's turn is worked out from the hips: first its place in the curl, then
        // sideways. (Turned bone by bone, a sideways bend twisted the curl out of shape.)
        var tailTurns: [String: simd_quatf] = [:]
        var curl: Float = 0
        for n in 1...18 {
            let name = String(format: "Tail%02d", n)
            curl += pitches[name] ?? 0
            tailTurns[name] = hips * turn(Float(min(n, 7)) * (tailBend - 1.6 * sway), up) * turn(curl, left)
        }
        var globals = restLocal
        var locals = model.jointTransforms
        guard locals.count == restLocal.count else { return }
        for i in order {
            let parent = parents[i].map { globals[$0] } ?? matrix_identity_float4x4
            var g = parent * restLocal[i]
            if let whole = tailTurns[names[i]] {
                let place = g.columns.3
                g = simd_float4x4(whole) * restGlobal[i]
                g.columns.3 = place
                globals[i] = g
                continue
            }
            var rotation: simd_quatf?
            switch names[i] {
            case "Eye_L": rotation = turn(-leftEye.ahead, up) * turn(leftEye.up, forward)
            case "Eye_R": rotation = turn(rightEye.ahead, up) * turn(-rightEye.up, forward)
            case "Pelvis": rotation = hips
            // The body bends gently from side to side; the neck undoes it, so the head stays steady.
            case "Spine1", "Spine2", "Spine3": rotation = turn(2.5 * sway + backBend, up)
            case "Neck1": rotation = turn(-3 * sway + neckBend, up)
            case "Neck2": rotation = turn(-2.5 * sway + neckBend, up)
            case "Head": rotation = turn(-2 * sway + neckBend, up)
            case let name: rotation = pitches[name].map { turn($0, left) }
            }
            if let rotation {                        // about the bone's own joint
                let place = g.columns.3
                g = simd_float4x4(rotation) * g
                g.columns.3 = place
            }
            if names[i] == "Pelvis", let stance {
                // Crouched 6 pt, riding up 2 pt with each rock, leaning 2 pt to the side.
                let rise = (Float(stance.rise) * 2 - 6.15) / Self.pointsPerUnit
                g.columns.3 += SIMD4(left * (0.010 * sway) + up * rise, 0)
            }
            globals[i] = g
        }
        if let stance, stance.feet.count == legs.count {
            for (leg, foot) in zip(legs, stance.feet) { reach(leg, for: foot, in: &globals) }
        }
        for i in order {
            let parent = parents[i].map { globals[$0] } ?? matrix_identity_float4x4
            locals[i] = Transform(matrix: parent.inverse * globals[i])
        }
        model.jointTransforms = locals

        // Facing along the line, back up; then turned for the view.
        let scale = Self.pointsPerUnit * Self.metersPerPoint
        let facing = simd_float3x3(simd_quatf(angle: Float(heading), axis: [0, 0, 1]))
            * simd_float3x3(rows: [forward, left, up])
        let view = fromAbove ? matrix_identity_float3x3
            : simd_float3x3(simd_quatf(angle: -.pi / 2 + 0.14, axis: [1, 0, 0]))     // seen 8° from above
        let turned = view * facing
        var place = -(turned * ground) * scale
        if let stance {
            place += view * SIMD3(Float(stance.shiftRight), Float(stance.shiftAway), 0) * Self.metersPerPoint
        }
        if !fromAbove { place.y -= Float(Self.groundBelowMiddle) * Self.metersPerPoint }
        carrier.transform = Transform(scale: SIMD3(repeating: scale), rotation: simd_quatf(turned), translation: place)
        carrier.isEnabled = true
    }

    /// Step 5a: bends a leg at the elbow or knee so its wrist or ankle is over `foot`.
    private func reach(_ leg: (root: Int, middle: Int, end: Int), for foot: ChameleonGait.Foot,
                       in globals: inout [simd_float4x4]) {
        func place(_ m: simd_float4x4) -> SIMD3<Float> { [m.columns.3.x, m.columns.3.y, m.columns.3.z] }
        let restRoot = place(restGlobal[leg.root]), restMiddle = place(restGlobal[leg.middle]), restEnd = place(restGlobal[leg.end])
        let upper = simd_length(restMiddle - restRoot), lower = simd_length(restEnd - restMiddle)
        let root = place(globals[leg.root])

        // The wrist or ankle is 0.025 above the ground; a lifted foot goes up 0.045 more (9 pt).
        let ppu = Self.pointsPerUnit, lift = Float(foot.lift)
        let target = ground + forward * (Float(foot.along) / ppu) + left * (Float(foot.left) / ppu) + up * (0.025 + 0.045 * lift)
        let way = target - root
        let distance = min(simd_length(way), 0.985 * (upper + lower))
        let direction = simd_normalize(way)

        // It bends the same way as in the model's own stance.
        let restAxis = simd_normalize(restEnd - restRoot)
        var bend = restMiddle - restRoot
        bend -= restAxis * simd_dot(bend, restAxis)
        bend = simd_normalize(bend - direction * simd_dot(bend, direction))
        let cosine = min(max((upper * upper + distance * distance - lower * lower) / (2 * upper * distance), -1), 1)
        let middle = root + direction * (upper * cosine) + bend * (upper * sqrt(1 - cosine * cosine))
        let end = root + direction * distance

        func set(_ joint: Int, _ rotation: simd_quatf, at p: SIMD3<Float>) {
            var g = simd_float4x4(rotation) * restGlobal[joint]
            g.columns.3 = SIMD4(p, 1)
            globals[joint] = g
        }
        set(leg.root, simd_quatf(from: (restMiddle - restRoot) / upper, to: simd_normalize(middle - root)), at: root)
        set(leg.middle, simd_quatf(from: (restEnd - restMiddle) / lower, to: simd_normalize(end - middle)), at: middle)
        // The foot stays flat on the ground; lifted, the toes hang.
        set(leg.end, simd_quatf(angle: Float(foot.yaw), axis: up) * simd_quatf(angle: 0.56 * lift, axis: left), at: end)
    }
}
