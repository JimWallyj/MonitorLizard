//
//  Lizard3DViews.swift
//  MonitorLizard
//
//  What a lizard renderer provides: one small square view that LizardAnimator
//  moves around the habitat, posing the lizard inside it each frame.
//  Phase 6 step 3: only the real-model renderer (LizardManualRenderer) remains;
//  the Phase 1 test renderers (2D canvas, RealityView, ARView, stand-in) are gone.
//

import AppKit

protocol LizardRendering: AnyObject {
    var view: NSView { get }
    /// Leg geometry for the gait, when the renderer's lizard differs from the stand-in.
    var gaitConfig: LizardGait.Config? { get }
    func apply(_ pose: LizardPose, simulation: WanderSimulation)
    func setResolutionScale(_ scale: CGFloat)
    /// Phase 5 step 2: draw the lizard this many times its normal size (0.5…1.5).
    func setSizeScale(_ scale: CGFloat)
}

extension LizardRendering {
    var gaitConfig: LizardGait.Config? { nil }
    /// Step 6 test: pixels per point to draw at. Only the manual 3D renderer uses it.
    func setResolutionScale(_ scale: CGFloat) {}
    func setSizeScale(_ scale: CGFloat) {}
}
