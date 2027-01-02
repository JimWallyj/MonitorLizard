//
//  ChameleonHabitat.swift
//  MonitorLizard
//
//  The chameleon's place on the desktop: a see-through window covering the display,
//  behind the user's windows; clicks pass through it. Version 2 step 5a: he walks
//  along the bottom of the screen, or the top of the Dock, and turns round at the
//  ends. Separate from the monitor lizard's code.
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
    @ObservationIgnored private var walker: ChameleonWalker?
    @ObservationIgnored private var size: Double = 1
    @ObservationIgnored private var lastTick: CFTimeInterval?
    private static let frameRate = 15.0

    // MARK: - HabitatPresenting

    func show() {
        if window == nil { open() }
        setPaused(false)
        window?.orderFrontRegardless()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        lastTick = nil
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
        walker = nil
        lastTick = nil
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
        Task { [weak self] in
            var result = "Out, behind your windows."
            do { try await picture.model.load() } catch { result = "Couldn't load him: \(error)" }
            guard let self, self.picture === picture else { return }
            self.status = result
            TestControls.log("Monitor Lizard: chameleon: \(result)")
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / Self.frameRate, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)    // also while a menu is open
        self.timer = timer
    }

    private func tick() {
        guard let window, let picture, let screen = NSScreen.screens.first else { return }
        // Paused: once he has been drawn, nothing more needs doing.
        if isPaused, picture.framesDrawn >= 3 {
            timer?.invalidate()
            timer = nil
            return
        }
        let defaults = UserDefaults.standard
        if window.frame != screen.frame { window.setFrame(screen.frame, display: false) }

        // He lives at 100% size on a line measured to match; the size setting magnifies everything.
        let newSize = min(max(defaults.object(forKey: LizardAnimator.sizeKey) as? Double ?? 1, 0.5), 1.5)
        let area = screen.visibleFrame
        let line = Double(area.minX - screen.frame.minX) / newSize ... Double(area.maxX - screen.frame.minX) / newSize
        var walker = self.walker ?? ChameleonWalker(x: (line.lowerBound + line.upperBound) / 2, facing: Bool.random() ? 1 : -1)
        if newSize != size { walker.move(to: walker.x * size / newSize) }
        size = newSize

        let pose = ChameleonPose(rawValue: defaults.string(forKey: Self.poseKey) ?? "") ?? .walking
        let moves = !isPaused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let now = CACurrentMediaTime()
        if moves, pose == .walking, picture.model.isReady {
            walker.update(by: min(now - (lastTick ?? now), 0.25), on: line)
        }
        lastTick = now
        self.walker = walker

        // The ground: the top of the Dock if it's at the bottom, otherwise the bottom of the screen.
        // (3 pt up, so the near feet stand on the line and the far ones just behind it.)
        let fromAbove = defaults.bool(forKey: Self.fromAboveKey)
        let scale = CGFloat(size), above: CGFloat = fromAbove ? 45 : 3
        let ground = CGPoint(x: CGFloat(walker.bodyX) * scale, y: area.minY - screen.frame.minY + above * scale)
        picture.draw(pose: pose, stance: pose == .walking ? walker.stance : nil, heading: walker.heading,
                     at: ground, size: scale, fromAbove: fromAbove,
                     seeThrough: defaults.object(forKey: Self.seeThroughKey) as? Double ?? SkinFilter.defaultAmount,
                     eyesMove: moves)
    }
}

/// What he's drawn in: a square picture, with a soft shadow on the ground under him, that moves about
/// in the window.
final class ChameleonPicture: NSView {

    let model = ChameleonModel()
    private let renderer: RealityRenderer?
    /// Step 3c: the see-through skin. He's drawn on the canvas first, then filtered onto the screen.
    private let skin = SkinFilter()
    private var canvas: (drawing: any MTLTexture, reading: any MTLTexture)?
    /// Holds the shadow and the picture; moved as one.
    private let mover = CALayer()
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
        // Each new picture appears in the same instant as the move that goes with it, so his planted
        // feet stay still on the desktop.
        metalLayer.presentsWithTransaction = true
        shadowLayer.shadowColor = CGColor(gray: 0, alpha: 1)
        shadowLayer.shadowOffset = .zero
        let host = CALayer()                         // layer-hosting view: we own the layers
        mover.addSublayer(shadowLayer)
        mover.addSublayer(metalLayer)
        host.addSublayer(mover)
        layer = host
        wantsLayer = true
        renderer?.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
        renderer?.entities.append(model.root)
        renderer?.activeCamera = model.camera
    }

    required init?(coder: NSCoder) { nil }

    /// - Parameter point: the ground under the middle of his body, in the window (from its bottom left).
    func draw(pose: ChameleonPose, stance: ChameleonStance?, heading: Double, at point: CGPoint, size: CGFloat,
              fromAbove: Bool, seeThrough: Double, eyesMove: Bool) {
        guard let renderer, model.isReady, !frameInFlight else { return }
        let now = CACurrentMediaTime()
        let elapsed = min(now - lastTime, 0.2)
        lastTime = now
        if eyesMove {
            leftEye.update(by: elapsed)
            rightEye.update(by: elapsed)
        }
        model.apply(pose, stance: stance, heading: heading, leftEye: leftEye.gaze, rightEye: rightEye.gaze,
                    fromAbove: fromAbove)

        let scale = window?.backingScaleFactor ?? 2
        let side = ChameleonModel.viewSize * size
        metalLayer.drawableSize = CGSize(width: (side * scale).rounded(), height: (side * scale).rounded())
        // What changes on screen when this picture is ready.
        let below: CGFloat = fromAbove ? 0 : ChameleonModel.groundBelowMiddle
        let origin = CGPoint(x: point.x - side / 2, y: point.y - side / 2 + below * size)
        let show: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            self.mover.frame = CGRect(x: origin.x, y: origin.y, width: side, height: side)
            self.metalLayer.frame = CGRect(x: 0, y: 0, width: side, height: side)
            self.metalLayer.contentsScale = scale
            self.updateShadow(heading: heading, fromAbove: fromAbove, size: size, seeThrough: seeThrough)
        }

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
                Task { @MainActor in
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    show()
                    finishedDrawable.present()
                    CATransaction.commit()
                    self?.frameInFlight = false
                }
            }
            try renderer.updateAndRender(deltaTime: elapsed, cameraOutput: output, onComplete: { _ in
                if let filter, let drawn,
                   let work = filter.prepare(from: drawn, to: finishedDrawable.texture, amount: amount) {
                    work.addCompletedHandler { _ in finished() }
                    work.commit()
                } else {
                    finished()
                }
            })
            framesDrawn += 1
        } catch {
            frameInFlight = false
            TestControls.log("Monitor Lizard: chameleon drawing failed: \(error)")
        }
    }

    private func updateShadow(heading: Double, fromAbove: Bool, size: CGFloat, seeThrough: Double) {
        let side = ChameleonModel.viewSize * size, middle = side / 2
        shadowLayer.frame = CGRect(x: 0, y: 0, width: side, height: side)
        // Under the feet in side view, shorter as he turns to face the viewer; under the body (and a
        // little down) from above.
        let along = CGFloat(abs(cos(heading)))
        let width = (34 + 46 * along) * size
        let rect = fromAbove
            ? CGRect(x: middle - 42 * size, y: middle - 15 * size, width: 84 * size, height: 22 * size)
            : CGRect(x: middle - width / 2, y: middle - 44 * size, width: width, height: 4 * size)
        shadowLayer.shadowPath = CGPath(ellipseIn: rect, transform: nil)
        shadowLayer.shadowRadius = (fromAbove ? 6 : 3) * size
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
