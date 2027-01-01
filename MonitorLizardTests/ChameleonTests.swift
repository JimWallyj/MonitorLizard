//
//  ChameleonTests.swift
//  MonitorLizardTests
//
//  Version 2 step 3b: the chameleon's model and standing pose.
//

import RealityKit
import Testing
@testable import MonitorLizard

@MainActor
struct ChameleonTests {

    @Test func modelLoadsWithItsBones() async throws {
        let model = try await ChameleonModel.loadSkinned()
        let bones = Set(model.jointNames.map(ChameleonModel.shortName))
        #expect(bones.count == 40)
        #expect(bones.isSuperset(of: ChameleonModel.neededBones))
        // Every bone a pose turns has to exist.
        for pose in ChameleonPose.allCases {
            #expect(bones.isSuperset(of: pose.pitches.keys), "\(pose)")
        }
    }

    @Test func tailWindsIntoASpiral() {
        let turns = ChameleonPose.standing.pitches
        let total = turns.filter { $0.key.hasPrefix("Tail") }.values.reduce(0, +)
        #expect(total < -360)                        // more than once round
        #expect(ChameleonPose.straightTail.pitches.isEmpty)
        #expect((ChameleonPose.mouthOpen.pitches["Jaw"] ?? 0) > 0)
    }
}
