//
//  LizardManualRenderer.swift
//  MonitorLizard
//
//  3D lizard drawn by RealityKit's RealityRenderer, frame by frame, only when
//  our LizardAnimator ticks (30 fps walking, 15 resting, none while paused).
//  RealityView and ARView redraw at the display's full refresh rate on their
//  own, which costs far more power for a slow-moving lizard.
//
//  Each frame renders into a CAMetalLayer drawable with a transparent
//  background, then presents it.
//

import AppKit
import Metal
import QuartzCore
import RealityKit

/// A 3D lizard scene the manual renderer can draw: the stand-in or the real model.
protocol LizardScene3D: AnyObject {
    var root: Entity { get }
    var camera: PerspectiveCamera { get }
    var gaitConfig: LizardGait.Config? { get }
    func apply(_ pose: LizardPose)
}

extension Lizard3DModel: LizardScene3D {
    var gaitConfig: LizardGait.Config? { nil }
}

final class LizardManualRenderer: LizardRendering {

    private let model: any LizardScene3D
    var gaitConfig: LizardGait.Config? { model.gaitConfig }
    private let renderer: RealityRenderer?
    private let metalLayer = CAMetalLayer()
    private var lastRenderTime = CACurrentMediaTime()
    private var frameInFlight = false
    private var preferredScale: CGFloat = 2
    private let shadow = ContactShadow(size: Lizard3DModel.viewSize)

    func setResolutionScale(_ scale: CGFloat) {
        preferredScale = scale
    }

    /// Phase 5 step 2: the whole picture (lizard and shadow) is drawn `scale` times bigger: the view
    /// grows, the drawing layers are magnified about its centre, and the Metal drawable gets more
    /// pixels so it stays sharp. The scene and camera don't change.
    private var sizeScale: CGFloat = 1
    func setSizeScale(_ scale: CGFloat) {
        guard scale != sizeScale, scale > 0 else { return }
        sizeScale = scale
        let side = Lizard3DModel.viewSize * scale
        let center = CGPoint(x: view.frame.midX, y: view.frame.midY)
        view.frame = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        // Round 2: no implicit Core Animation here. By default a change to a layer's frame or
        // transform animates over 0.25 s, which made the lizard swoop off and back on each resize.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.setAffineTransform(.identity)
        content.frame = CGRect(x: (side - Lizard3DModel.viewSize) / 2, y: (side - Lizard3DModel.viewSize) / 2,
                               width: Lizard3DModel.viewSize, height: Lizard3DModel.viewSize)
        content.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.commit()
    }
    private let content = CALayer()
    let view: NSView

    init(scene: any LizardScene3D = Lizard3DModel()) {
        model = scene
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.framebufferOnly = false
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = CGColor(gray: 0, alpha: 0)

        let hostView = NSView(frame: CGRect(x: 0, y: 0,
                                            width: Lizard3DModel.viewSize,
                                            height: Lizard3DModel.viewSize))
        // Layer-hosting view: we own the layers. The soft shadow sits underneath
        // the lizard's drawing.
        let container = CALayer()
        container.frame = hostView.bounds
        // Phase 5 step 2: the shadow and lizard sit in `content`, which is magnified for the size setting.
        content.frame = hostView.bounds
        metalLayer.frame = content.bounds
        content.addSublayer(shadow.layer)
        content.addSublayer(metalLayer)
        container.addSublayer(content)
        hostView.layer = container
        hostView.wantsLayer = true
        view = hostView

        do {
            let renderer = try RealityRenderer()
            renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
            renderer.entities.append(model.root)
            renderer.activeCamera = model.camera
            self.renderer = renderer
        } catch {
            TestControls.log("Monitor Lizard: RealityRenderer unavailable: \(error)")
            self.renderer = nil
        }
    }

    func apply(_ pose: LizardPose, simulation: WanderSimulation) {
        let start = CACurrentMediaTime()
        model.apply(pose)
        let posed = CACurrentMediaTime()
        FrameTimings.add("rig", posed - start)
        if renderFrame() {
            shadow.update(pose, liftHeight: (gaitConfig ?? LizardGait.Config()).liftHeight)
        }
        FrameTimings.add("submit", CACurrentMediaTime() - posed)
    }

    /// Returns true if a frame was submitted.
    @discardableResult
    private func renderFrame() -> Bool {
        // Skip this tick if the GPU hasn't finished the previous frame.
        guard let renderer, !frameInFlight else { return false }

        // Phase 5 step 2: more pixels when drawn bigger, so the magnified lizard stays sharp.
        let scale = min(preferredScale, view.window?.backingScaleFactor ?? 2) * sizeScale
        let side = (Lizard3DModel.viewSize * scale).rounded()
        if metalLayer.contentsScale != scale { metalLayer.contentsScale = scale }
        if metalLayer.drawableSize.width != side {
            metalLayer.drawableSize = CGSize(width: side, height: side)
        }

        guard let drawable = metalLayer.nextDrawable() else { return false }

        let now = CACurrentMediaTime()
        let deltaTime = min(now - lastRenderTime, 0.1)
        lastRenderTime = now

        do {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            frameInFlight = true
            nonisolated(unsafe) let finishedDrawable = drawable
            let submitted = CACurrentMediaTime()
            try renderer.updateAndRender(deltaTime: deltaTime, cameraOutput: output, onComplete: { [weak self] _ in
                finishedDrawable.present()
                let finished = CACurrentMediaTime()
                Task { @MainActor in
                    self?.frameInFlight = false
                    FrameTimings.add("gpu wait", finished - submitted)
                }
            })
            return true
        } catch {
            frameInFlight = false
            TestControls.log("Monitor Lizard: render failed: \(error)")
            return false
        }
    }
}
