//
//  ChameleonPreview.swift
//  MonitorLizard
//
//  Version 2 step 3b (test): the chameleon standing still on the desktop, in a
//  small window of his own. He can be dragged around to see him against
//  different parts of the wallpaper. Nothing here touches the monitor lizard.
//

import AppKit
import Metal
import Observation
import QuartzCore
import RealityKit

@Observable
final class ChameleonPreview {

    static let shared = ChameleonPreview()

    nonisolated static let shownKey = "chameleonPreview"
    nonisolated static let poseKey = "chameleonPose"
    nonisolated static let fromAboveKey = "chameleonFromAbove"
    /// Step 3c: how much the wallpaper shows through his green skin (0…1).
    nonisolated static let seeThroughKey = "chameleonSeeThrough"

    /// What happened, for the test controls.
    private(set) var status = ""

    @ObservationIgnored private var window: HabitatWindow?
    @ObservationIgnored private var picture: ChameleonPicture?
    @ObservationIgnored private var timer: Timer?

    /// Shows or hides him, to match the test switch.
    func update() {
        UserDefaults.standard.bool(forKey: Self.shownKey) ? show() : hide()
    }

    private func show() {
        guard window == nil, let screen = NSScreen.screens.first else { return }
        status = "Loading…"
        let picture = ChameleonPicture()
        let window = HabitatWindow.make(for: screen, content: picture)
        window.ignoresMouseEvents = false            // so he can be dragged
        let side = ChameleonModel.viewSize
        window.setFrame(CGRect(x: screen.visibleFrame.midX - side / 2, y: screen.visibleFrame.midY - side / 2,
                               width: side, height: side), display: false)
        self.window = window
        self.picture = picture
        window.orderFrontRegardless()
        Task { [weak self, weak picture] in
            do {
                try await picture?.model.load()
                self?.status = "On the desktop, behind your windows. Drag him to move him."
            } catch {
                self?.status = "Couldn't load him: \(error)"
            }
            TestControls.log("Monitor Lizard: chameleon: \(self?.status ?? "")")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func hide() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        picture = nil
        status = ""
    }

    private func tick() {
        let defaults = UserDefaults.standard
        // The switch also goes off when the test controls are hidden.
        guard defaults.bool(forKey: Self.shownKey), let window, let picture else { return hide() }

        // The size setting, keeping his middle in place.
        let size = defaults.object(forKey: LizardAnimator.sizeKey) as? Double ?? 1
        let side = ChameleonModel.viewSize * min(max(size, 0.5), 1.5)
        if abs(window.frame.width - side) > 0.5 {
            let f = window.frame
            window.setFrame(CGRect(x: f.midX - side / 2, y: f.midY - side / 2, width: side, height: side), display: false)
        }
        picture.draw(pose: ChameleonPose(rawValue: defaults.string(forKey: Self.poseKey) ?? "") ?? .standing,
                     fromAbove: defaults.bool(forKey: Self.fromAboveKey), side: side,
                     seeThrough: defaults.object(forKey: Self.seeThroughKey) as? Double ?? SkinFilter.defaultAmount)
    }
}

/// The square picture he's drawn in, with a soft shadow on the ground under him.
final class ChameleonPicture: NSView {

    let model = ChameleonModel()
    private let renderer: RealityRenderer?
    /// Step 3c: the see-through skin. He's drawn on the canvas first, then filtered onto the screen.
    private let skin = SkinFilter()
    private var canvas: (drawing: any MTLTexture, reading: any MTLTexture)?
    private let metalLayer = CAMetalLayer()
    private let shadowLayer = CALayer()
    private var frameInFlight = false
    private var lastTime = CACurrentMediaTime()
    private var leftEye = WanderingEye(), rightEye = WanderingEye()

    init() {
        renderer = try? RealityRenderer()
        super.init(frame: CGRect(x: 0, y: 0, width: ChameleonModel.viewSize, height: ChameleonModel.viewSize))
        metalLayer.device = skin?.device ?? MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = skin == nil ? .bgra8Unorm_srgb : .bgra8Unorm   // the filter writes plain values
        metalLayer.framebufferOnly = false
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = CGColor(gray: 0, alpha: 0)
        shadowLayer.shadowColor = CGColor(gray: 0, alpha: 1)
        shadowLayer.shadowOffset = .zero
        let host = CALayer()                         // layer-hosting view: we own the layers
        host.addSublayer(shadowLayer)
        host.addSublayer(metalLayer)
        layer = host
        wantsLayer = true
        renderer?.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
        renderer?.entities.append(model.root)
        renderer?.activeCamera = model.camera
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    func draw(pose: ChameleonPose, fromAbove: Bool, side: CGFloat, seeThrough: Double) {
        guard let renderer, model.isReady, !frameInFlight else { return }
        let now = CACurrentMediaTime()
        let elapsed = min(now - lastTime, 0.2)
        lastTime = now
        leftEye.update(by: elapsed)
        rightEye.update(by: elapsed)
        model.apply(pose, leftEye: leftEye.gaze, rightEye: rightEye.gaze, fromAbove: fromAbove)

        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = CGRect(x: 0, y: 0, width: side, height: side)
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: (side * scale).rounded(), height: (side * scale).rounded())
        updateShadow(fromAbove: fromAbove, side: side, seeThrough: seeThrough)
        CATransaction.commit()

        guard let drawable = metalLayer.nextDrawable() else { return }
        if let skin, canvas?.drawing.width != drawable.texture.width {
            canvas = skin.makeCanvas(side: drawable.texture.width)
        }
        if skin != nil, canvas == nil { return }
        do {
            let target = canvas?.drawing ?? drawable.texture
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: target))
            frameInFlight = true
            nonisolated(unsafe) let finishedDrawable = drawable
            nonisolated(unsafe) let drawn = canvas?.reading
            let filter = skin
            let amount = Float(seeThrough)
            let finished: @Sendable () -> Void = { [weak self] in
                Task { @MainActor in self?.frameInFlight = false }
            }
            try renderer.updateAndRender(deltaTime: elapsed, cameraOutput: output, onComplete: { _ in
                if let filter, let drawn,
                   let work = filter.prepare(from: drawn, to: finishedDrawable.texture, amount: amount) {
                    work.present(finishedDrawable)
                    work.addCompletedHandler { _ in finished() }
                    work.commit()
                } else {
                    finishedDrawable.present()
                    finished()
                }
            })
        } catch {
            frameInFlight = false
            TestControls.log("Monitor Lizard: chameleon drawing failed: \(error)")
        }
    }

    private func updateShadow(fromAbove: Bool, side: CGFloat, seeThrough: Double) {
        let k = side / ChameleonModel.viewSize, middle = side / 2
        shadowLayer.frame = CGRect(x: 0, y: 0, width: side, height: side)
        // Under the feet in side view; under the body (down and right of it) from above.
        let rect = fromAbove
            ? CGRect(x: middle - 30 * k, y: middle - 15 * k, width: 84 * k, height: 22 * k)
            : CGRect(x: middle - 22 * k, y: middle - 44 * k, width: 74 * k, height: 4 * k)
        shadowLayer.shadowPath = CGPath(ellipseIn: rect, transform: nil)
        shadowLayer.shadowRadius = (fromAbove ? 6 : 3) * k
        // From above the shadow is mostly under him, where it would show through: lighter then.
        shadowLayer.shadowOpacity = fromAbove ? Float(0.5 - 0.25 * seeThrough) : 0.5
    }
}

/// One eye looking about on its own: it holds still, then swivels somewhere new.
struct WanderingEye {
    private(set) var gaze = ChameleonModel.Gaze()
    private var target = ChameleonModel.Gaze()
    private var hold: Double = 1

    mutating func update(by elapsed: Double) {
        hold -= elapsed
        if hold <= 0 {
            target = ChameleonModel.Gaze(ahead: .random(in: -45...28), up: .random(in: -18...28))
            hold = .random(in: 0.8...2.8)
        }
        let ease = Float(1 - exp(-elapsed * 9))
        gaze.ahead += (target.ahead - gaze.ahead) * ease
        gaze.up += (target.up - gaze.up) * ease
    }
}
