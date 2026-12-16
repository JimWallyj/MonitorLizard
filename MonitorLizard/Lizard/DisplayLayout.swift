//
//  DisplayLayout.swift
//  MonitorLizard
//
//  Phase 6 step 4 (multiple displays): where the displays are and which edges they share.
//  The lizard lives on one display at a time (its habitat window covers that display). It can
//  walk to another display only through a stretch of edge the two displays share.
//
//  Frames are in AppKit's global coordinates (points, y up, the menu-bar display at the
//  origin). "Habitat" coordinates are a display's own, as the habitat view uses them:
//  origin at the display's top-left, y down.
//

import CoreGraphics

nonisolated struct DisplayLayout: Sendable {
    struct Display: Sendable, Equatable {
        let id: UInt32
        let frame: CGRect
    }

    enum Edge: Sendable, Equatable, CaseIterable { case left, right, top, bottom }

    /// A way across: through `edge` of the display the lizard is on, anywhere in `range`
    /// (habitat coordinates along that edge: y for left/right, x for top/bottom), onto `to`.
    struct Crossing: Sendable, Equatable {
        let edge: Edge
        let range: ClosedRange<CGFloat>
        let to: UInt32
    }

    /// The menu-bar display first.
    let displays: [Display]

    var primary: Display? { displays.first }

    func display(_ id: UInt32) -> Display? { displays.first { $0.id == id } }

    /// Shared stretches of edge at least `minLength` points long.
    func crossings(from id: UInt32, minLength: CGFloat = 200) -> [Crossing] {
        guard let d = display(id)?.frame else { return [] }
        var result: [Crossing] = []
        for other in displays where other.id != id {
            let o = other.frame
            func add(_ edge: Edge, _ lo: CGFloat, _ hi: CGFloat) {
                guard hi - lo >= minLength else { return }
                result.append(Crossing(edge: edge, range: lo...hi, to: other.id))
            }
            if abs(o.minX - d.maxX) < 1 || abs(o.maxX - d.minX) < 1 {
                // Side by side: the overlap in height, as habitat y (down from this display's top).
                let lo = max(d.minY, o.minY), hi = min(d.maxY, o.maxY)
                add(abs(o.minX - d.maxX) < 1 ? .right : .left, d.maxY - hi, d.maxY - lo)
            }
            if abs(o.minY - d.maxY) < 1 || abs(o.maxY - d.minY) < 1 {
                // One above the other: the overlap in width, as habitat x.
                let lo = max(d.minX, o.minX), hi = min(d.maxX, o.maxX)
                add(abs(o.minY - d.maxY) < 1 ? .top : .bottom, lo - d.minX, hi - d.minX)
            }
        }
        return result
    }

    /// Edges of `id` that touch another display anywhere (the glass trick avoids them).
    func sharedEdges(of id: UInt32) -> Set<Edge> {
        Set(crossings(from: id, minLength: 1).map(\.edge))
    }

    /// Add this to a point in `from`'s habitat coordinates to get the same spot in `to`'s.
    func offset(from: UInt32, to: UInt32) -> CGPoint {
        guard let a = display(from)?.frame, let b = display(to)?.frame else { return .zero }
        return CGPoint(x: a.minX - b.minX, y: b.maxY - a.maxY)
    }

    /// The display's top-left corner in Quartz window coordinates (y down from the top of the
    /// menu-bar display), where window lists give their frames.
    func quartzOrigin(of id: UInt32) -> CGPoint {
        guard let d = display(id)?.frame, let p = primary?.frame else { return .zero }
        return CGPoint(x: d.minX, y: p.maxY - d.maxY)
    }
}
