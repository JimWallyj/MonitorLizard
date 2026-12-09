//
//  SizeTests.swift
//  MonitorLizardTests
//
//  Phase 5 step 2: the lizard's size.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct SizeTests {

    @Test func rescalingKeepsTheMiddleAndTheBodyLength() {
        var sim = WanderSimulation(start: CGPoint(x: 400, y: 300), heading: 0.3,
                                   bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), seed: 1)
        sim.laneY = 290
        let c = sim.spine.count / 2
        let middle = sim.spine[c]
        sim.scale(by: 2)
        #expect(abs(sim.spine[c].x - middle.x * 2) < 0.001 && abs(sim.spine[c].y - middle.y * 2) < 0.001)
        #expect(sim.laneY == 580)
        // The body keeps its own length in lizard units.
        for i in 1..<sim.spine.count {
            let gap = hypot(sim.spine[i].x - sim.spine[i - 1].x, sim.spine[i].y - sim.spine[i - 1].y)
            #expect(abs(gap - sim.config.segmentSpacing) < 0.001)
        }
        sim.scale(by: 0.5)
        #expect(abs(sim.spine[c].x - middle.x) < 0.001 && abs(sim.spine[c].y - middle.y) < 0.001)
    }
}
