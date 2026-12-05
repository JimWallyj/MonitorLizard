//
//  Straighten.swift
//  MonitorLizard
//
//  Phase 4 step 3 round 3 (developer, 2026-12-04): asleep, the lizard lies
//  stretched out straight, tail included. Eases the frame's body onto a
//  straight line through the hips, pointing the way the front of the body
//  points. Legs move with the part of the body they hang from. Works on the
//  pose (sim coordinates), so every renderer gets it.
//

import CoreGraphics

nonisolated enum Straighten {

    /// Moves `pose` `amount` (0…1) of the way to lying straight. `pivot` = the body point at the hips.
    static func apply(to pose: inout LizardPose, amount: CGFloat, pivot: Int) {
        let n = pose.body.count
        guard amount > 0.001, n >= 3 else { return }
        let p = min(max(pivot, 1), n - 1)
        let old = pose.body.map(\.center)
        let (points, turns) = straightened(old, amount: amount, pivot: p)
        for i in 0..<n { pose.body[i].center = points[i] }

        func move(_ q: CGPoint, with i: Int) -> CGPoint {
            let c = cos(turns[i]), s = sin(turns[i])
            let d = CGPoint(x: q.x - old[i].x, y: q.y - old[i].y)
            return CGPoint(x: points[i].x + d.x * c - d.y * s, y: points[i].y + d.x * s + d.y * c)
        }
        for k in pose.legs.indices {
            let base = pose.legs[k].base
            let i = old.indices.min { hypot(old[$0].x - base.x, old[$0].y - base.y)
                                      < hypot(old[$1].x - base.x, old[$1].y - base.y) }!
            pose.legs[k].base = move(pose.legs[k].base, with: i)
            pose.legs[k].knee = move(pose.legs[k].knee, with: i)
            pose.legs[k].foot = move(pose.legs[k].foot, with: i)
        }
        pose.headAngle += turns[0]
        pose.snoutCenter = move(pose.snoutCenter, with: 0)
        pose.eyes = pose.eyes.map { move($0, with: 0) }
    }

    /// The body points moved toward a straight line, and how much each has turned.
    static func straightened(_ q: [CGPoint], amount a: CGFloat, pivot p: Int)
        -> (points: [CGPoint], turns: [CGFloat]) {
        let n = q.count
        let toHead = CGPoint(x: q[0].x - q[p].x, y: q[0].y - q[p].y)
        let length = max(hypot(toHead.x, toHead.y), 0.001)
        let dir = CGPoint(x: toHead.x / length, y: toHead.y / length)
        let lineAngle = atan2(dir.y, dir.x)
        // Signed distance along the body from the hips (+ toward the head).
        var along = [CGFloat](repeating: 0, count: n)
        if p > 0 { for i in stride(from: p - 1, through: 0, by: -1) { along[i] = along[i + 1] + hypot(q[i].x - q[i + 1].x, q[i].y - q[i + 1].y) } }
        if p < n - 1 { for i in (p + 1)..<n { along[i] = along[i - 1] - hypot(q[i].x - q[i - 1].x, q[i].y - q[i - 1].y) } }
        var points = q, turns = [CGFloat](repeating: 0, count: n)
        for i in 0..<n {
            let target = CGPoint(x: q[p].x + dir.x * along[i], y: q[p].y + dir.y * along[i])
            points[i] = CGPoint(x: q[i].x + (target.x - q[i].x) * a, y: q[i].y + (target.y - q[i].y) * a)
            // This point's own heading (toward the head) now, and the line's.
            let ahead = q[max(i - 1, 0)], behind = q[min(i + 1, n - 1)]
            let heading = atan2(ahead.y - behind.y, ahead.x - behind.x)
            var d = lineAngle - heading
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            turns[i] = d * a
        }
        return (points, turns)
    }
}
