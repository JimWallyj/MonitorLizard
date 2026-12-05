//
//  HabitatView.swift
//  MonitorLizard
//
//  The habitat window's content: a plain, see-through AppKit view whose
//  y axis points down (matching the simulation). It holds one small lizard
//  view that LizardAnimator moves around; nothing else is drawn, so the
//  rest of the screen is never repainted.
//

import AppKit

final class HabitatView: NSView {

    override var isFlipped: Bool { true }

    /// Phase 4 step 4: set by the animator while the pointer is over a resting lizard.
    var takesClicks = false
    /// Called on a click while `takesClicks` is on.
    var onClick: (() -> Void)?

    /// Normally no part in mouse handling (the window ignores the mouse too).
    override func hitTest(_ point: NSPoint) -> NSView? { takesClicks ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}
