//
//  Ledges.swift
//  MonitorLizard
//
//  Phase 3 step 2: the ledges the lizard can walk along in side view.
//
//  A ledge is a horizontal edge with room above it for the lizard: the top edge
//  of an app window, and the bottom of the screen (the top of the Dock when the
//  Dock is at the bottom). Parts covered by windows in front, or without enough
//  clear space above (the lizard is always behind windows), are left out, and
//  pieces shorter than the lizard are dropped.
//

import CoreGraphics

nonisolated struct Ledge: Equatable, Sendable {
    /// The edge line, in the surface's own coordinates (see `angle`): for a ledge, its height in
    /// habitat coordinates (top-left origin, y down).
    let y: CGFloat
    /// The walkable stretch along the edge (surface coordinates).
    let xRange: ClosedRange<CGFloat>
    /// The window whose edge this is; nil for the screen bottom / Dock top.
    let windowID: Int?
    /// Phase 3 step 4: how the surface is turned on screen. 0 = a horizontal ledge (surface
    /// coordinates are screen coordinates); −90° = a window's LEFT side (walking "right" along
    /// it goes up the screen); +90° = a window's RIGHT side (walking "right" goes down). In every
    /// case smaller y is outside the window, where the lizard's back is.
    var angle: CGFloat = 0

    var length: CGFloat { xRange.upperBound - xRange.lowerBound }
    var isWindowSide: Bool { angle != 0 }

    /// Screen point → this kind of surface's coordinates.
    static func toSurface(_ p: CGPoint, angle: CGFloat) -> CGPoint { rotate(p, by: -angle) }
    /// Surface coordinates → screen point.
    static func toScreen(_ p: CGPoint, angle: CGFloat) -> CGPoint { rotate(p, by: angle) }
    static func rotate(_ p: CGPoint, by a: CGFloat) -> CGPoint {
        guard a != 0 else { return p }
        let c = cos(a), s = sin(a)
        return CGPoint(x: p.x * c - p.y * s, y: p.x * s + p.y * c)
    }
}

/// Phase 3 step 4 round 2: where the lizard can go over a window corner from its surface to the
/// next one (a side and the top edge of the same window). The lizard walks straight on through the
/// corner as if the two surfaces were unfolded into one strip; the picture folds it over the corner.
nonisolated struct CornerLink: Equatable, Sendable {
    /// The corner, along the current surface (its coordinates).
    let x: CGFloat
    /// +1 if the corner is at the far (larger-x) end of the current surface, −1 at the near end.
    let sign: CGFloat
    /// The surface on the other side of the corner.
    let next: Ledge
    /// Add this to the lizard's coordinates once it's fully over the corner, to get the next
    /// surface's coordinates (it keeps walking the same way).
    let shift: CGPoint
}

nonisolated enum LedgeFinder {

    /// Corners of `surface` that lead onto another surface of the same window: both surfaces must
    /// reach the corner (not cut short by a window in front, the menu bar or the screen edge).
    static func corners(of surface: Ledge, in surfaces: [Ledge], windows: [ScreenWindow],
                        tolerance: CGFloat = 2) -> [CornerLink] {
        guard let id = surface.windowID, let f = windows.first(where: { $0.id == id })?.frame else { return [] }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= tolerance }
        func find(_ angle: CGFloat, _ test: (Ledge) -> Bool) -> Ledge? {
            surfaces.first { $0.windowID == id && $0.angle == angle && test($0) }
        }
        var links: [CornerLink] = []
        switch surface.angle {
        case 0:                                                      // a window top
            if near(surface.xRange.lowerBound, f.minX),
               let left = find(-.pi / 2, { near($0.xRange.upperBound, -f.minY) }) {
                // Walking left off the top, down the left side (which runs "up" as x grows).
                links.append(CornerLink(x: f.minX, sign: -1, next: left,
                                        shift: CGPoint(x: -f.minY - f.minX, y: left.y - surface.y)))
            }
            if near(surface.xRange.upperBound, f.maxX),
               let right = find(.pi / 2, { near($0.xRange.lowerBound, f.minY) }) {
                links.append(CornerLink(x: f.maxX, sign: 1, next: right,
                                        shift: CGPoint(x: f.minY - f.maxX, y: right.y - surface.y)))
            }
        case let a where a < 0:                                      // left side, top end
            if near(surface.xRange.upperBound, -f.minY),
               let top = find(0, { near($0.xRange.lowerBound, f.minX) }) {
                links.append(CornerLink(x: -f.minY, sign: 1, next: top,
                                        shift: CGPoint(x: f.minX + f.minY, y: top.y - surface.y)))
            }
        default:                                                     // right side, top end
            if near(surface.xRange.lowerBound, f.minY),
               let top = find(0, { near($0.xRange.upperBound, f.maxX) }) {
                links.append(CornerLink(x: f.minY, sign: -1, next: top,
                                        shift: CGPoint(x: f.maxX - f.minY, y: top.y - surface.y)))
            }
        }
        return links
    }


    /// - Parameters:
    ///   - windows: app windows, front to back (as `WindowScanner` returns them).
    ///   - bottomY: the screen bottom, or the top of the Dock.
    ///   - clearance: clear space needed above a ledge for the lizard's body.
    ///   - minLength: shortest usable piece (the lizard is ~131 pt long).
    ///   - topMargin: keep clear of the menu bar.
    static func ledges(windows: [ScreenWindow], bottomY: CGFloat, bounds: CGRect,
                       clearance: CGFloat = 40, minLength: CGFloat = 170,
                       topMargin: CGFloat = 30) -> [Ledge] {
        var candidates: [(y: CGFloat, range: ClosedRange<CGFloat>, id: Int?, blockers: ArraySlice<ScreenWindow>)] = []
        for (k, window) in windows.enumerated() {
            let lo = max(window.frame.minX, bounds.minX), hi = min(window.frame.maxX, bounds.maxX)
            guard hi > lo else { continue }
            candidates.append((window.frame.minY, lo...hi, window.id, windows[..<k]))
        }
        candidates.append((bottomY, bounds.minX...bounds.maxX, nil, windows[...]))

        var result: [Ledge] = []
        for c in candidates {
            guard c.y - clearance >= bounds.minY + topMargin, c.y <= bounds.maxY else { continue }
            // The space just above the edge, where the lizard's body goes.
            let band = CGRect(x: bounds.minX, y: c.y - clearance, width: bounds.width, height: clearance + 4)
            var pieces = [c.range]
            for blocker in c.blockers where blocker.frame.intersects(band) {
                pieces = pieces.flatMap { subtract(blocker.frame.minX...blocker.frame.maxX, from: $0) }
            }
            for piece in pieces where piece.upperBound - piece.lowerBound >= minLength {
                result.append(Ledge(y: c.y, xRange: piece, windowID: c.id))
            }
        }
        return result
    }

    /// Phase 3 step 4: the left and right sides of windows, for climbing. Same rules as ledges:
    /// clear space outside the side (the lizard's body goes there), not covered by windows in
    /// front, between the menu bar and the Dock, and at least `minLength` long.
    static func sides(windows: [ScreenWindow], bounds: CGRect, bottomY: CGFloat,
                      clearance: CGFloat = 40, minLength: CGFloat = 170, topMargin: CGFloat = 30) -> [Ledge] {
        var result: [Ledge] = []
        let top = bounds.minY + topMargin
        for (k, window) in windows.enumerated() {
            let lo = max(window.frame.minY, top), hi = min(window.frame.maxY, bottomY)
            guard hi - lo >= minLength else { continue }
            for left in [true, false] {
                let lineX = left ? window.frame.minX : window.frame.maxX
                let outside = left ? lineX - clearance : lineX + clearance
                guard outside >= bounds.minX, outside <= bounds.maxX else { continue }
                let band = CGRect(x: left ? lineX - clearance : lineX - 4, y: lo,
                                  width: clearance + 4, height: hi - lo)
                var pieces = [lo...hi]
                for blocker in windows[..<k] where blocker.frame.intersects(band) {
                    pieces = pieces.flatMap { subtract(blocker.frame.minY...blocker.frame.maxY, from: $0) }
                }
                for piece in pieces where piece.upperBound - piece.lowerBound >= minLength {
                    if left {   // angle −90°: surface x = −screen y, surface y = screen x
                        result.append(Ledge(y: lineX, xRange: (-piece.upperBound)...(-piece.lowerBound),
                                            windowID: window.id, angle: -.pi / 2))
                    } else {    // angle +90°: surface x = screen y, surface y = −screen x
                        result.append(Ledge(y: -lineX, xRange: piece, windowID: window.id, angle: .pi / 2))
                    }
                }
            }
        }
        return result
    }

    /// `range` with `cut` removed: zero, one or two pieces.
    static func subtract(_ cut: ClosedRange<CGFloat>, from range: ClosedRange<CGFloat>) -> [ClosedRange<CGFloat>] {
        guard cut.upperBound > range.lowerBound, cut.lowerBound < range.upperBound else { return [range] }
        var pieces: [ClosedRange<CGFloat>] = []
        if cut.lowerBound > range.lowerBound { pieces.append(range.lowerBound...cut.lowerBound) }
        if cut.upperBound < range.upperBound { pieces.append(cut.upperBound...range.upperBound) }
        return pieces
    }

    /// The surface nearest a screen point: distance from its edge line, plus how far beyond its
    /// ends the point is.
    static func nearest(to point: CGPoint, in ledges: [Ledge]) -> Ledge? {
        ledges.min { score($0, point) < score($1, point) }
    }

    /// Phase 4: pick a surface to climb at random, nearer ones more likely (`random` in 0..<1).
    /// The screen bottom is a little less likely than window edges.
    static func choose(near point: CGPoint, in ledges: [Ledge], random: Double) -> Ledge? {
        guard !ledges.isEmpty else { return nil }
        let weights = ledges.map { ledge -> Double in
            let w = exp(-Double(score(ledge, point)) / 500)
            return ledge.windowID == nil ? w * 0.6 : w
        }
        var r = random * weights.reduce(0, +)
        for (ledge, w) in zip(ledges, weights) {
            if r < w { return ledge }
            r -= w
        }
        return ledges.last
    }

    private static func score(_ ledge: Ledge, _ screenPoint: CGPoint) -> CGFloat {
        let p = Ledge.toSurface(screenPoint, angle: ledge.angle)
        let outside = max(ledge.xRange.lowerBound - p.x, 0) + max(p.x - ledge.xRange.upperBound, 0)
        return abs(ledge.y - p.y) + outside
    }
}
