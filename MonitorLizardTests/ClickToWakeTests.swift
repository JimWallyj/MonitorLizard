//
//  ClickToWakeTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 4: reactions to a click.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct ClickToWakeTests {

    @Test func startledOutOfABaskQuickly() {
        var config = RestBehaviour.Config()
        config.baskChance = [.top: 1]
        var r = RestBehaviour(config: config, seed: 1)
        let started = r.lizardStopped(in: .top)
        #expect(started)
        for _ in 0..<60 { r.update(deltaTime: 0.05) }          // flat out after 3 s
        #expect(r.bask == 1)
        r.startle()
        for _ in 0..<6 { r.update(deltaTime: 0.05) }           // 0.3 s: up, head high
        #expect(r.bask == 0 && r.lift == 1)
        for _ in 0..<10 { r.update(deltaTime: 0.05) }          // and ready to run within a second
        #expect(!r.holdsStill)
    }

    @Test func startledAwakeFromSleep() {
        var config = RestBehaviour.Config()
        config.baskChance = [:]
        config.lookChance = [:]
        config.forceSleep = true
        var r = RestBehaviour(config: config, seed: 2)
        let started = r.lizardStopped(in: .top, canSleep: true)
        #expect(started)
        for _ in 0..<100 { r.update(deltaTime: 0.05) }
        #expect(r.isAsleep)
        r.startle()
        for _ in 0..<20 { r.update(deltaTime: 0.05) }
        #expect(!r.holdsStill && r.activity == .none)
    }

    @Test func tongueFlicksSoonWhenAsked() {
        var tongue = TongueFlick(seed: 4)
        for _ in 0..<200 { tongue.update(isWalking: false, deltaTime: 0.05) }   // somewhere in its cycle
        while tongue.isActive { tongue.update(isWalking: false, deltaTime: 0.05) }
        tongue.flickSoon()
        var out = false
        for _ in 0..<12 {                                      // within 0.6 s
            tongue.update(isWalking: false, deltaTime: 0.05)
            if tongue.extent > 0 { out = true }
        }
        #expect(out)
    }
}
