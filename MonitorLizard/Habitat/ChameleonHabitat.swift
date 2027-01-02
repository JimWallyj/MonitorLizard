//
//  ChameleonHabitat.swift
//  MonitorLizard
//
//  The chameleon's place on the desktop: a small see-through window of his own,
//  behind the user's windows. Version 2 step 4: for now he stands still and looks
//  about; the walk comes next. Separate from the monitor lizard's code.
//  While the test controls are showing he can be dragged around; otherwise clicks
//  pass through him.
//

import AppKit
import Metal
import Observation
import QuartzCore
import RealityKit

@Observable
final class ChameleonHabitat: HabitatPresenting {

    static let shared = ChameleonHabitat()

    // Test controls.
    nonisolated static let poseKey = "chameleonPose"
    nonisolated static let fromAboveKey = "chameleonFromAbove"
    /// Step 3c: how much the wallpaper shows through his green skin (0…1).
    nonisolated static let seeThroughKey = "chameleonSeeThrough"

    /// What happened, for the test controls.
    private(set) var status = ""

    @ObservationIgnored private var window: HabitatWindow?
    @ObservationIgnored private var picture: ChameleonPicture?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isPaused = false

    // MARK: - HabitatPresenting

    func show() {
        if window == nil { open() }
        setPaused(false)
        window?.orderFrontRegardless()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        picture?.framesDrawn = 0
        if window != nil { startTimer() }            // when pausing, it stops itself (see tick)
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        picture = nil
        isPaused = false
        status = ""
    }

    // MARK: - Private

    private func open() {
        guard let screen = NSScreen.screens.first else { return }
        status = "Loading…"
        let picture = ChameleonPicture()
        let window = HabitatWindow.make(for: screen, content: picture)
        self.window = window
        self.picture = picture
        center(window, on: screen, side: ChameleonModel.viewSize)
        Task { [weak self] in
            var result = "On the desktop, behind your windows. Drag him to move him."
            do { try await picture.model.load() } catch { result = "Couldn't load him: \(error)" }
            guard let self, self.picture === picture else { return }
            self.status = result
            TestControls.log("Monitor Lizard: chameleon: \(result)")
        }
    }

    private func center(_ window: NSWindow, on screen: NSScreen, side: CGFloat) {
        let area = screen.visibleFrame
        window.setFrame(CGRect(x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side), display: false)
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard let window, let picture else { return }
        // Paused: once he has been drawn, nothing more needs doing.
        if isPaused, picture.framesDrawn >= 3 {
            timer?.invalidate()
            timer = nil
            return
        }
        let defaults = UserDefaults.standard
        let dragging = TestControls.isVisible
        if window.ignoresMouseEvents == dragging { window.ignoresMouseEvents = !dragging }

        // The size setting, keeping his middle in place.
        let size = defaults.object(forKey: LizardAnimator.sizeKey) as? Double ?? 1
        let side = ChameleonModel.viewSize * min(max(size, 0.5), 1.5)
        let f = window.frame
        if abs(f.width - side) > 0.5 {
            window.setFrame(CGRect(x: f.midX - side / 2, y: f.midY - side / 2, width: side, height: side), display: false)
        }
        // A display was unplugged or changed size: back to the middle of the main one.
        if !NSScreen.screens.contains(where: { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) }),
           let screen = NSScreen.screens.first {
            center(window, on: screen, side: side)
        }
        picture.draw(pose: ChameleonPose(rawValue: defaults.string(forKey: Self.poseKey) ?? "") ?? .standing,
                     fromAbove: defaults.bool(forKey: Self.fromAboveKey), side: side,
                     seeThrough: defaults.object(forKey: Self.seeThroughKey) as? Double ?? SkinFilter.defaultAmount,
                     eyesMove: !isPaused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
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
    /// Pictures drawn since this was last set to 0.
    var framesDrawn = 0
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

    func draw(pose: ChameleonPose, fromAbove: Bool, side: CGFloat, seeThrough: Double, eyesMove: Bool) {
        guard let renderer, model.isReady, !frameInFlight else { return }
        let now = CACurrentMediaTime()
        let elapsed = min(now - lastTime, 0.2)
        lastTime = now
        if eyesMove {
            leftEye.update(by: elapsed)
            rightEye.update(by: elapsed)
        }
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
            framesDrawn += 1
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
