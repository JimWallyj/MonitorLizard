//
//  ChameleonTests.swift
//  MonitorLizardTests
//
//  Version 2 step 3b: the chameleon's model and standing pose.
//

import Metal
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

    /// Step 3c: green skin lets the background through; orange skin and empty space don't change.
    @Test func onlyGreenSkinIsSeeThrough() throws {
        let filter = try #require(SkinFilter())
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 3, height: 1, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        let from = try #require(filter.device.makeTexture(descriptor: d))
        let to = try #require(filter.device.makeTexture(descriptor: d))
        let area = MTLRegionMake2D(0, 0, 3, 1)
        let dots: [UInt8] = [50, 140, 40, 255, 30, 90, 180, 255, 0, 0, 0, 0]      // blue, green, red, alpha
        func filtered(_ amount: Float) throws -> [UInt8] {
            from.replace(region: area, mipmapLevel: 0, withBytes: dots, bytesPerRow: 12)
            let work = try #require(filter.prepare(from: from, to: to, amount: amount))
            work.commit()
            work.waitUntilCompleted()
            var result = [UInt8](repeating: 0, count: 12)
            to.getBytes(&result, bytesPerRow: 12, from: area, mipmapLevel: 0)
            return result
        }
        #expect(try filtered(0) == dots)                     // switched off: untouched
        let result = try filtered(0.75)
        #expect(result[3] < 170)                             // green: see-through
        #expect(Array(result[4...]) == Array(dots[4...]))    // orange and empty: untouched
    }
}
