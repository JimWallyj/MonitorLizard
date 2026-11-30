//
//  LedgeTests.swift
//  MonitorLizardTests
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct LedgeTests {
    let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func windowTopAndScreenBottomAreLedges() {
        let w = ScreenWindow(id: 7, frame: CGRect(x: 300, y: 300, width: 600, height: 400))
        let ledges = LedgeFinder.ledges(windows: [w], bottomY: 880, bounds: bounds)
        #expect(ledges.contains(Ledge(y: 300, xRange: 300...900, windowID: 7)))
        #expect(ledges.contains(Ledge(y: 880, xRange: 0...1440, windowID: nil)))
    }

    @Test func windowInFrontSplitsALedge() {
        let front = ScreenWindow(id: 1, frame: CGRect(x: 500, y: 200, width: 200, height: 300))
        let back = ScreenWindow(id: 2, frame: CGRect(x: 300, y: 300, width: 600, height: 400))
        let ledges = LedgeFinder.ledges(windows: [front, back], bottomY: 880, bounds: bounds)
        let backPieces = ledges.filter { $0.windowID == 2 }.map(\.xRange)
        #expect(backPieces == [300...500, 700...900])
        #expect(ledges.contains(Ledge(y: 200, xRange: 500...700, windowID: 1)))
    }

    @Test func shortPiecesAreDropped() {
        let front = ScreenWindow(id: 1, frame: CGRect(x: 400, y: 100, width: 400, height: 300))
        let back = ScreenWindow(id: 2, frame: CGRect(x: 300, y: 300, width: 600, height: 400))
        let ledges = LedgeFinder.ledges(windows: [front, back], bottomY: 880, bounds: bounds)
        // What's left of the back window's top edge: 300...400 and 800...900, both under 170 pt.
        #expect(!ledges.contains { $0.windowID == 2 })
    }

    @Test func edgesTooNearTheTopAreSkipped() {
        let w = ScreenWindow(id: 3, frame: CGRect(x: 100, y: 50, width: 600, height: 400))
        let ledges = LedgeFinder.ledges(windows: [w], bottomY: 880, bounds: bounds)
        #expect(!ledges.contains { $0.windowID == 3 })
    }

    @Test func nearestLedgePrefersTheOneBelowTheLizard() {
        let a = Ledge(y: 300, xRange: 300...900, windowID: 1)
        let b = Ledge(y: 880, xRange: 0...1440, windowID: nil)
        #expect(LedgeFinder.nearest(to: CGPoint(x: 600, y: 320), in: [a, b]) == a)
        #expect(LedgeFinder.nearest(to: CGPoint(x: 1200, y: 700), in: [a, b]) == b)
    }
}

struct WindowSideTests {
    let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func windowSidesAreClimbable() {
        let w = ScreenWindow(id: 4, frame: CGRect(x: 400, y: 200, width: 500, height: 400))
        let sides = LedgeFinder.sides(windows: [w], bounds: bounds, bottomY: 880)
        // Left side: angle −90°, edge at x 400, running up the screen (surface x = −screen y).
        #expect(sides.contains(Ledge(y: 400, xRange: -600 ... -200, windowID: 4, angle: -.pi / 2)))
        // Right side: angle +90°, edge at x 900 (surface y = −screen x), surface x = screen y.
        #expect(sides.contains(Ledge(y: -900, xRange: 200...600, windowID: 4, angle: .pi / 2)))
    }

    @Test func windowInFrontCoversPartOfASide() {
        let front = ScreenWindow(id: 1, frame: CGRect(x: 300, y: 350, width: 150, height: 300))
        let back = ScreenWindow(id: 2, frame: CGRect(x: 400, y: 100, width: 500, height: 700))
        let left = LedgeFinder.sides(windows: [front, back], bounds: bounds, bottomY: 880)
            .filter { $0.windowID == 2 && $0.angle < 0 }
        // The back window's left side (x 400, y 100…800) loses y 350…650 to the front window.
        #expect(left.map(\.xRange) == [-350 ... -100, -800 ... -650].filter { $0.upperBound - $0.lowerBound >= 170 })
    }

    @Test func surfaceCoordinatesRoundTrip() {
        let p = CGPoint(x: 123, y: 456)
        for angle in [0, -CGFloat.pi / 2, CGFloat.pi / 2] {
            let back = Ledge.toScreen(Ledge.toSurface(p, angle: angle), angle: angle)
            #expect(abs(back.x - p.x) < 0.001 && abs(back.y - p.y) < 0.001)
        }
        // On a left side, walking "right" in surface coordinates goes up the screen.
        let up = Ledge.toScreen(CGPoint(x: 1, y: 0), angle: -.pi / 2)
        #expect(abs(up.x) < 0.001 && abs(up.y + 1) < 0.001)
    }
}
