//
//  LizardAnimator.swift
//  MonitorLizard
//
//  The lizard's frame clock. A display link ticks at up to 24 frames a
//  second while walking and 10 while resting; each tick steps the
//  simulation, moves the small lizard view to follow it, and poses the
//  lizard. SwiftUI is not involved per frame.
//

import AppKit
import QuartzCore

final class LizardAnimator: NSObject {

    nonisolated static let walkingFrameRate: Float = 24
    nonisolated static let restingFrameRate: Float = 10
    nonisolated static let sleepingFrameRate: Float = 5
    /// Phase 6 step 1: quick movements (tongue flick, a window being dragged, falling, a startle and
    /// hurrying off) keep 20 fps even though the walk is drawn at 10.
    nonisolated static let quickFrameRate: Float = 20
    /// Phase 6 step 1 round 2: the tongue is out about a third of the walking time, so at 20 fps it
    /// undid much of the saving. 15 fps keeps it smooth for half the extra cost.
    nonisolated static let tongueFrameRate: Float = 15

    /// Frame rate to ask for, given what the lizard is doing.
    nonisolated static func preferredFrameRate(isWalking: Bool) -> Float {
        isWalking ? walkingFrameRate : restingFrameRate
    }

    private let container: NSView
    private var kind: RendererKind
    private var renderer: any LizardRendering
    private var simulation: WanderSimulation?
    private var gait: LizardGait?
    private var headLook = HeadLook()
    private var tongue = TongueFlick()
    // Phase 3 step 2: the ledge the lizard walks along in side view.
    private var currentLedge: Ledge?
    private var currentLedgeWindowOrigin: CGPoint?
    /// Step 5b: the window's size when the lizard got on (a big shrink = minimising: the surface is going).
    private var currentLedgeWindowSize: CGSize?
    /// Step 5c: the window's frame last frame (a sudden change = minimising, maximising, closing).
    private var currentLedgeLastFrame: CGRect?
    /// Step 5c: after a fall (or when there's nowhere to climb), stay on the wallpaper until then.
    private var quietUntil: CFTimeInterval = 0
    /// Step 5c: falling from a window side also carries it away from the window (screen points).
    private var fallAway: CGPoint = .zero
    private var fallAwayDirection: CGPoint = .zero
    /// Phase 3 step 4: the angle of the lizard's own coordinates on screen: 0 on the wallpaper,
    /// the glass and ledges; ±90° while on a window side.
    private var simAngle: CGFloat = 0
    /// Round 2: corners of the current surface the lizard may go over.
    private var corners: [CornerLink] = []
    nonisolated static let preferSidesKey = "lizardPreferSides"

    private var lastLedgeScan: CFTimeInterval = 0
    private var lastWindowMove: CFTimeInterval = -10

    // Phase 3 step 3: moving between surfaces. The View menu sets `requestedView`; the lizard
    // then walks and rolls (or goes round the screen edge) until `viewMode` matches it.
    private enum Move {
        case none
        case toLedge(Ledge, direction: CGFloat)                 // top view: walking to a ledge
        case rolling(toSide: Bool, progress: Double, direction: CGFloat)
        case offEdge(next: LizardView, edge: ScreenEdge)        // walking off the screen
        case onEdge                                             // walking back on
        case falling(progress: Double)                          // step 5: dropped off a surface
        case crossing(edge: DisplayLayout.Edge, to: UInt32)     // Phase 6 step 4: to another display
    }
    private enum ScreenEdge { case left, right, top, bottom }
    private var move = Move.none
    private var requestedView: LizardView = .top
    /// Phase 4 step 1: the lizard chooses where to go (View menu "Auto").
    private var brain = BehaviourBrain()
    private var autoChoose = true
    /// Phase 4 step 2: basking and looking around when it stops.
    private var rest = RestBehaviour()
    private var restHeld = false
    private var wasWalking = true
    /// Phase 5 step 2: the lizard's size (0.5…1.5). The lizard lives in a world measured in its own
    /// units: everything on screen (bounds, windows, the Dock, the pointer) is divided by this, and
    /// its position multiplied by it, so every distance (steps, edge gaps, corners, clicks) scales.
    nonisolated static let sizeKey = "lizardSize"
    private var sizeScale: CGFloat = 1
    /// Phase 4 step 6 round 2: walking time since the last stop, and when to stop next.
    /// Phase 5 step 3: Reduce Motion is on and the lizard has been put to sleep for it.
    private var reduceMotionSleep = false
    private var walkedFor: Double = 0
    private var nextStopAfter: Double = 20
    /// Phase 4 step 4: click-to-wake.
    nonisolated static let clickToWakeKey = "lizardClickToWake"
    private var bodyOnScreen: [CGPoint] = []        // body points on screen, for the click test
    private var noticeUntil: CFTimeInterval = 0     // turned to look at the pointer after a click
    private var noticeHeld = false
    private var hurryUntil: CFTimeInterval = 0      // hurrying off after a startle
    private var pendingHurry: CGPoint?              // pointer to hurry away from, once it's up
    private var sideBlend: CGFloat = 1
    private var moving: Bool { if case .none = move { return false } else { return true } }
    private var falling: Bool { if case .falling = move { return true } else { return false } }
    /// Phase 3 step 5: how far (points, down the screen) the lizard has dropped while falling.
    private var fallDrop: CGFloat = 0
    private var movedThisTick = false
    /// Test switch (Phase 3): the natural side-view walk, read from UserDefaults.
    private var naturalWalk: Bool {
        UserDefaults.standard.object(forKey: Self.naturalWalkKey) as? Bool ?? true
    }
    nonisolated static let naturalWalkKey = "lizardNaturalSideWalk"
    nonisolated static let halfSpeedKey = "lizardHalfSpeed"
    /// The walk plays at this fraction of its designed speed (a slow, deliberate prowl).
    nonisolated static let walkTimeScale = 0.5
    private var breathing = Breathing()
    private var lastDrawTime: CFTimeInterval = 0
    private var lastDrawnBreath: CGFloat = 0
    private var lastDrawnThroat: CGFloat = 0
    private var viewMode: LizardView = .top
    private var forceLook = false
    private var lastDrawnPointer: CGPoint?

    // Step 5: following window edges.
    private var followEdges = false
    private var edgePlanner = EdgePlanner()
    private var followedWindow: ScreenWindow?
    private var lastWindowScan: CFTimeInterval = 0
    private var windows: [ScreenWindow] = []
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var currentRate: Float = 0
    private var preset: PerformancePreset = .lowFPS
    /// What was last drawn while resting, so an unchanged pose isn't redrawn.
    private var lastRestingTongueOut: Bool?

    // Diagnostics (Phase 1): how often the clock really ticks vs. how often we draw.
    private var ticksSinceReport = 0
    private var drawsSinceReport = 0
    private var lastReportTime: CFTimeInterval?
    private var lastReportCPU: Double?

    var isPaused = false {
        didSet {
            lastTimestamp = nil
            if isPaused, simulation != nil, displayLink != nil {
                // Phase 5 step 3: tongue in before freezing. Draw a few more (frozen) frames with
                // it retracted, then stop the clock.
                tongue.retractNow()
                framesBeforePause = 3
                displayLink?.isPaused = false
            } else {
                framesBeforePause = 0
                displayLink?.isPaused = isPaused
            }
        }
    }
    /// Frozen frames still to draw before the clock stops (so the tongue is seen going in).
    private var framesBeforePause = 0

    init(container: NSView, kind: RendererKind) {
        self.container = container
        self.kind = kind
        self.renderer = Self.makeRenderer(for: kind)
        super.init()
        container.addSubview(renderer.view)
        (container as? HabitatView)?.onClick = { [weak self] in self?.lizardClicked() }
    }

    func start() {
        guard displayLink == nil else { return }
        let link = container.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        setFrameRate(Self.walkingFrameRate)
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        renderer.view.removeFromSuperview()
    }

    /// Switch renderer (2D / RealityView / ARView) without losing the lizard's place.
    func setKind(_ newKind: RendererKind) {
        guard newKind != kind else { return }
        renderer.view.removeFromSuperview()
        kind = newKind
        renderer = Self.makeRenderer(for: newKind)
        renderer.setResolutionScale(preset.resolutionScale)
        renderer.setSizeScale(sizeScale)
        container.addSubview(renderer.view)
        if let simulation { place(simulation, force: true) }
    }

    /// Phase 1 test switches from the control window: camera view and "look at me".
    /// Step 6 test switch: drawing resolution and walking frame rate.
    func setPreset(_ newPreset: PerformancePreset) {
        guard newPreset != preset else { return }
        preset = newPreset
        renderer.setResolutionScale(newPreset.resolutionScale)
        if let simulation { place(simulation, force: true) }
    }

    /// `view` nil = Auto: the lizard chooses where to go itself (Phase 4).
    func setTestOptions(view: LizardView?, forceLook: Bool, followEdges: Bool) {
        if followEdges != self.followEdges {
            self.followEdges = followEdges
            if !followEdges {                       // switched off: drop any route
                simulation?.follow([])
                followedWindow = nil
            }
        }
        let auto = view == nil
        let newView = view ?? requestedView
        guard newView != requestedView || forceLook != self.forceLook || auto != autoChoose else { return }
        if auto && !autoChoose { brain = BehaviourBrain(startingIn: newView) }
        autoChoose = auto
        requestedView = newView
        // Before the lizard is out, or with the 2D stand-in, switch at once; otherwise it moves
        // there (Phase 3 step 3).
        if simulation == nil { viewMode = newView }
        self.forceLook = forceLook
        if let simulation { place(simulation, force: true) }
    }

    // MARK: - Frame loop

    @objc private func tick(_ link: CADisplayLink) {
        if framesBeforePause > 0 {
            // Pausing: nothing moves; just redraw with the tongue in, then stop.
            if let simulation { place(simulation, force: true) }
            framesBeforePause -= 1
            if framesBeforePause == 0 { link.isPaused = true }
            return
        }
        let now = link.timestamp
        reportRates(at: now)
        let tickStart = CACurrentMediaTime()
        applySizeSetting()
        let bounds = simBounds

        var sim = simulation ?? WanderSimulation(start: CGPoint(x: bounds.midX, y: bounds.midY),
                                                 heading: .random(in: -.pi ... .pi),
                                                 bounds: bounds)
        // Test switch: "Half speed" plays the whole lizard at 50%, like slow motion.
        let timeScale = UserDefaults.standard.bool(forKey: Self.halfSpeedKey) ? 0.5 : 1.0
        let deltaTime = (lastTimestamp.map { now - $0 } ?? 0) * timeScale
        // The walk itself (body, legs, wave, tail, turns, rests) runs at half speed: chosen by the
        // developer on 2026-11-25 after trying the half-speed test. Tongue, breathing and head
        // movements keep their own tuned speeds.
        var walkDelta = deltaTime * Self.walkTimeScale
        if now < hurryUntil {
            // Phase 4 step 4: hurrying off after a startle: about 2.5× at first, easing back to its prowl.
            let left = (hurryUntil - now) / 2.0
            walkDelta *= 1 + 1.5 * min(max(left, 0), 1)
        }
        if autoChoose, simulation != nil {
            // Phase 4 step 1: stay a while, then choose somewhere new.
            // Phase 4 step 6: calm stays in each place longer, lively moves on sooner.
            brain.config.speedUp = (UserDefaults.standard.bool(forKey: BehaviourBrain.fastKey) ? 6 : 1)
                / Energy.calmness(Energy.current)
            let before = brain.wanted
            if brain.update(current: viewMode, isMoving: moving, canLeave: !rest.holdsStill, deltaTime: deltaTime) {
                // Phase 6 step 4: now and then, leaving the wallpaper means going to another display.
                let chance = UserDefaults.standard.bool(forKey: Displays.preferCrossKey) ? 1 : Displays.crossChance
                if viewMode == .top, brain.wanted != .top, !simCrossings().isEmpty,
                   Double.random(in: 0..<1) < chance {
                    brain.stayHere()
                    crossRequested = true
                    TestControls.log("Monitor Lizard: decided to go to another display")
                } else {
                    TestControls.log("Monitor Lizard: decided to go to \(placeName(brain.wanted))")
                }
            } else if brain.wanted != before {
                TestControls.log("Monitor Lizard: change of plan: staying on \(placeName(brain.wanted)) instead of going to \(placeName(before))")
            }
            requestedView = brain.wanted
        }
        let stepBounds = planMove(&sim, bounds: bounds, now: now, deltaTime: deltaTime)
        if moving, rest.activity != .none || restHeld {
            // A move or a fall cuts a bask or look-around short; it eases out as it goes.
            rest.cancel()
            if restHeld { sim.endRest(); restHeld = false }
            reduceMotionSleep = false          // falls asleep again once it has landed
        }
        if moving, pendingHurry != nil || noticeHeld {
            pendingHurry = nil
            if noticeHeld { noticeHeld = false; sim.endRest() }
        }
        sim.levelWalking = viewMode == .side
        if viewMode == .side { if sim.laneY == nil { sim.laneY = sim.head.y } } else { sim.laneY = nil }
        if UserDefaults.standard.bool(forKey: WanderSimulation.longRestsKey) {
            sim.config.pauseChance = 1
            sim.config.pauseRange = 10...20
        } else {
            let pauses = Energy.pauses(Energy.current)          // Phase 4 step 6
            sim.config.pauseChance = pauses.chance
            sim.config.pauseRange = pauses.range
        }
        // Natural walk, side view: tight, whipping turns (the body curls right round).
        sim.config.maxTurnRate = viewMode == .side && naturalWalk ? 3.2 : WanderSimulation.Config().maxTurnRate
        // Natural walk: the body wave does the undulating, so the path's own sashay is reduced.
        sim.config.swayAmount = naturalWalk ? 0.12 : WanderSimulation.Config().swayAmount
        sim.config.maxBend = naturalWalk ? 0.3 : nil        // ~17° per joint: no hairpin folds
        movedThisTick = false
        if viewMode == .side {
            // Step 5e: while falling, keep the surface it fell from (the fall is drawn against it),
            // but stop following its window or looking for others. (Treating a fall as "not in side
            // view" cleared the surface on the first frame: the lizard slid off and then jumped.)
            if !falling {
                followLedgeWindow(&sim, now: now)
                updateLedge(&sim, now: now, bounds: bounds)
            }
        } else if currentLedge != nil || sim.walkRangeX != nil {
            currentLedge = nil
            currentLedgeWindowOrigin = nil
            currentLedgeWindowSize = nil
            currentLedgeLastFrame = nil
            corners = []
            lastLedgeScan = 0
            sim.walkRangeX = nil
            setSimAngle(0, &sim)
        }
        // On a surface its own walking range and depth limit hold the lizard; the screen's limits
        // don't apply (round 2: past a corner the unfolded walk runs beyond them, which left it
        // walking on the spot).
        let walkBounds = viewMode == .side ? stepBounds.insetBy(dx: -4000, dy: -4000) : stepBounds
        let unstuckBefore = sim.unstuckCount
        sim.step(by: walkDelta, in: surfaceBounds(walkBounds))
        if sim.unstuckCount != unstuckBefore {
            let range = sim.walkRangeX.map { "\(Int($0.lowerBound))…\(Int($0.upperBound))" } ?? "none"
            TestControls.log("Monitor Lizard: was walking on the spot; new target. head \(Int(sim.head.x)),\(Int(sim.head.y)) "
                  + "lane \(sim.laneY.map { String(Int($0)) } ?? "none") range \(range) view \(viewMode)")
        }
        // Phase 5 step 3: with Reduce Motion on, the lizard stops and sleeps where it is (it stays out,
        // still but for its breathing) until Reduce Motion is turned off; then it wakes and stretches.
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion, !reduceMotionSleep, !moving {
            rest.cancel()
            rest.sleepNow()
            if !restHeld { sim.holdRest(); restHeld = true }
            noticeHeld = false
            pendingHurry = nil
            reduceMotionSleep = true
            TestControls.log("Monitor Lizard: Reduce Motion: going to sleep")
        } else if !reduceMotion, reduceMotionSleep {
            rest.wakeFromSleep()
            reduceMotionSleep = false
            TestControls.log("Monitor Lizard: Reduce Motion off: waking up")
        }
        // Phase 4 step 6 round 2: stop now and then along the way, not only on reaching a target.
        // Phase 6 step 1: also on the (often long) walk to a ledge or window side: a plain pause there,
        // then it carries on (a bask or look-around waits until it has arrived).
        var walkingToLedge = false
        if case .toLedge = move { walkingToLedge = true }
        if sim.isWalking, !moving || walkingToLedge, !sim.isFollowingRoute || walkingToLedge,
           !restHeld, !noticeHeld, pendingHurry == nil, now >= hurryUntil {
            walkedFor += deltaTime
            let alongSurface = viewMode != .side || abs(cos(sim.heading)) > 0.85
            if walkedFor >= nextStopAfter, alongSurface {
                let pauses = Energy.pauses(Energy.current)
                sim.stop(for: Double.random(in: pauses.range))
                walkedFor = 0
                nextStopAfter = Double.random(in: Energy.walkBetweenStops(Energy.current))
            }
        } else if !sim.isWalking {
            walkedFor = 0
        }
        // Phase 4 step 2: a stop may become a bask or a look around.
        // Phase 4 step 6: chances and times for the energy setting (the tests below override them).
        let energyConfig = Energy.restConfig(Energy.current)
        rest.config.baskTime = energyConfig.baskTime
        rest.config.sleepAfter = energyConfig.sleepAfter
        switch UserDefaults.standard.string(forKey: RestBehaviour.testKey) ?? "normal" {
        case "bask":
            rest.config.baskChance = [.side: 1, .top: 1]
            rest.config.lookChance = [:]
        case "look":
            rest.config.baskChance = [:]
            rest.config.lookChance = [.side: 1, .top: 1]
        case "tripod", "stretch", "scratch", "whip":
            // Phase 4 step 5 tests: every stop is that action (where it can happen).
            rest.config.baskChance = [:]
            rest.config.lookChance = [:]
        default:
            rest.config.baskChance = energyConfig.baskChance
            rest.config.lookChance = energyConfig.lookChance
        }
        let testName = UserDefaults.standard.string(forKey: RestBehaviour.testKey) ?? "normal"
        let defaults = energyConfig
        let always: [LizardView: Double] = [.side: 1, .top: 1]
        let actionTest = ["tripod", "stretch", "scratch", "whip"].contains(testName)
        rest.config.tripodChance = actionTest ? (testName == "tripod" ? always : [:]) : defaults.tripodChance
        rest.config.stretchChance = actionTest ? (testName == "stretch" ? always : [:]) : defaults.stretchChance
        rest.config.scratchChance = actionTest ? (testName == "scratch" ? always : [:]) : defaults.scratchChance
        rest.config.whipChance = actionTest ? (testName == "whip" ? always : [:]) : defaults.whipChance
        let sleepTest = UserDefaults.standard.string(forKey: RestBehaviour.testKey) == "sleep"
        rest.config.forceSleep = sleepTest
        rest.config.sleepTime = sleepTest ? 30...45 : energyConfig.sleepTime
        // Phase 4 step 3: it may sleep on the wallpaper or a top edge (window top, Dock top),
        // not on a window side or the glass.
        let canSleep = viewMode == .top
            || (viewMode == .side && sideBlend >= 1 && (currentLedge?.angle ?? 1) == 0 && corners.allSatisfy {
                abs(sim.spine[sim.spine.count / 2].x - $0.x) > 90 })   // round 2: was 170, which ruled out most of a window top
        if wasWalking, !sim.isWalking, !moving, !restHeld, rest.lizardStopped(in: viewMode, canSleep: canSleep) {
            sim.holdRest()
            restHeld = true
            let what: String
            switch rest.activity {
            case .bask: what = "basking"
            case .sleep: what = "dozing off"
            case .tripod: what = "rearing up on its hind legs"
            case .stretch: what = "stretching"
            case .scratch: what = "scratching the ground"
            case .tailWhip: what = "lashing its tail"
            default: what = "looking around"
            }
            TestControls.log("Monitor Lizard: \(what) on \(placeName(viewMode))")
        }
        let wasAsleepActivity = rest.activity == .sleep && rest.stage == .down
        rest.update(deltaTime: deltaTime)
        if noticeHeld, now >= noticeUntil {
            // The look at the pointer is over: walk on.
            noticeHeld = false
            if !restHeld { sim.endRest() }
        }
        if let from = pendingHurry, !rest.holdsStill, !moving {
            // Up from the startle: hurry away from where it was clicked.
            pendingHurry = nil
            hurryAway(from: from, &sim)
            hurryUntil = now + 2.0
        }
        if wasAsleepActivity, rest.activity == .sleep, rest.stage != .down { TestControls.log("Monitor Lizard: waking up") }
        if restHeld, !rest.holdsStill, !noticeHeld, pendingHurry == nil {
            sim.endRest()
            restHeld = false
            TestControls.log("Monitor Lizard: up and walking again")
        }
        wasWalking = sim.isWalking
        if viewMode == .side, !moving,
           let link = corners.first(where: { c in sim.spine.allSatisfy { c.sign * ($0.x - c.x) > 3 } }) {
            crossCorner(link, &sim)
        }
        if moving {
            // A move's own route is in charge.
        } else if followEdges && viewMode != .side {
            updateEdgeRoute(&sim, now: now, bounds: bounds)
        } else if sim.isFollowingRoute || !sim.obstacles.isEmpty {
            sim.follow([])                      // edges don't apply in side view or when switched off
            sim.obstacles = []
            followedWindow = nil
        }
        lastTimestamp = now
        simulation = sim

        // The real model has its own leg positions; rebuild the gait when they change.
        var wantedConfig = renderer.gaitConfig ?? LizardGait.Config()
        wantedConfig.naturalSwing = naturalWalk
        if naturalWalk {
            // Round 10: longer steps: use nearly all the legs' room (step after ~58% of it is used
            // behind the rest spot, land ~6.5 pt ahead). The reach check stops feet being dragged.
            wantedConfig.stepTrigger *= 1.12
            wantedConfig.stepLead = 0.62
            // Round 11: quicker leg swings (0.25 s), so a pair waiting for the other pair to land
            // isn't left stretched for long.
            wantedConfig.stepDuration = 0.25
        }
        // Side view is seen at a 20° tilt, so the sideways wave shows only a third as much: boost it.
        wantedConfig.waveScale = viewMode == .side ? 1.6 : 1     // round 6: 2.2 pushed the feet out of reach
        if viewMode == .side, naturalWalk {
            // Profile walk, round 2: a prowl, not a march. Feet lift only a little more
            // than before but reach further, in fewer, slower, sweeping steps.
            wantedConfig.liftHeight *= 1.4
            wantedConfig.stepDuration = 0.32          // round 11: was 0.42
            // (Round 7's shorter side-view steps removed in round 10: the reach check now
            // keeps planted feet within reach.)
        }
        if falling {
            // Step 5: scrambling legs while it falls: quick, short steps.
            wantedConfig.stepDuration = 0.1
            wantedConfig.stepTrigger *= 0.4
        }
        var gait: LizardGait
        if var existing = self.gait, existing.retune(wantedConfig) {
            gait = existing                     // settings changed in place: feet stay planted
        } else {
            gait = LizardGait(simulation: sim, config: wantedConfig)
        }
        gait.update(with: sim, deltaTime: walkDelta)
        self.gait = gait
        headLook.update(isResting: !sim.isWalking, forceLook: forceLook || now < noticeUntil, deltaTime: deltaTime)
        tongue.update(isWalking: sim.isWalking, calm: rest.activity == .bask,
                      asleep: rest.activity == .sleep && rest.stage == .down, deltaTime: deltaTime)
        breathing.update(isResting: !sim.isWalking, asleep: rest.isAsleep, deltaTime: deltaTime)
        FrameTimings.add("simulation", CACurrentMediaTime() - tickStart)

        place(sim, force: movedThisTick)
        updateClickable(sim)
        // Full rate while walking or while the tongue is flicking (it's quick).
        // Full rate while walking, flicking the tongue, or riding a window that's being moved.
        var falling = false
        if case .falling = move { falling = true }
        let quick = now - lastWindowMove < 0.5 || falling || now < hurryUntil || rest.activity == .startle
        let busy = sim.isWalking || quick || tongue.isActive
        // Phase 6 step 1: asleep, only the slow breath moves (drawn every 0.3 s), so tick at 5 a second
        // instead of 10.
        setFrameRate(quick ? max(preset.walkingFrameRate, Self.quickFrameRate)
                     : tongue.isActive ? max(preset.walkingFrameRate, Self.tongueFrameRate)
                     : busy ? preset.walkingFrameRate
                     : rest.isAsleep ? Self.sleepingFrameRate : Self.restingFrameRate)
    }

    private func place(_ sim: WanderSimulation, force: Bool = false) {
        let placeStart = CACurrentMediaTime()
        let center = sim.spine[sim.spine.count / 2]
        // Side view: measure depth from the lane line, so a lizard that has strayed off the lane
        // during a turn is drawn further back (higher) rather than the whole view drifting.
        let origin = viewMode == .side && naturalWalk ? CGPoint(x: center.x, y: sim.laneY ?? center.y) : center
        var pose = LizardPose(sim, gait: gait, relativeTo: origin)
        if rest.straight > 0 {
            // Phase 4 step 3 round 3: asleep, stretched out straight.
            Straighten.apply(to: &pose, amount: RestBehaviour.eased(rest.straight),
                             pivot: gait?.config.backSpineIndex ?? 6)
        }
        pose.view = viewMode
        pose.sideBlend = sideBlend
        pose.bask = RestBehaviour.eased(rest.bask)
        pose.rear = RestBehaviour.eased(rest.rear)
        pose.stand = RestBehaviour.eased(rest.stand)
        applySmallActions(to: &pose)
        pose.headLift = RestBehaviour.eased(rest.lift)
        // Basking or looking around takes over the head from the usual glances.
        let quiet = max(pose.bask, pose.headLift, pose.rear)
        pose.lookAtViewer = headLook.amount * (1 - quiet)
        pose.glance = headLook.glance * (1 - quiet) + rest.scan
        if viewMode == .side, let r = currentLedge?.xRange {
            pose.ledgeRange = (r.lowerBound - origin.x)...(r.upperBound - origin.x)
        }
        pose.tongueShape = tongue.shape
        pose.naturalWalk = naturalWalk
        if let gait {
            pose.liftHeight = gait.config.liftHeight
            pose.walkAmount = min(gait.tailAmplitude / max(gait.config.tailWaveAmplitude, 0.01), 1)
        }
        let breathStrength = BreathingPreset.current.multiplier
        pose.breath = breathing.chest * breathStrength
        // Round 3: no throat swell while lying flat. Swelling the neck can't be passed on exactly to
        // the head (RealityKit transforms have no shear), so the head swayed with each breath.
        pose.throat = breathing.throat * breathStrength * (1 - pose.bask)
        if tongue.extent > 0 {
            // The stand-ins draw the tongue as a line from the snout.
            let f = CGVector(dx: cos(pose.headAngle), dy: sin(pose.headAngle))
            let start = PlaceholderLizardRenderer.offset(pose.snoutCenter, by: f, 8)
            pose.tongue = (start, PlaceholderLizardRenderer.offset(start, by: f, 14 * tongue.extent * tongue.shape.reach))
        } else {
            pose.tongue = nil
        }
        let pointer = pointerLocation()
        pose.pointer = pointer.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }

        // While looking at the pointer, redraw when the pointer moves.
        let pointerMoved: Bool = {
            guard headLook.amount > 0.01, let pointer else { return false }
            guard let last = lastDrawnPointer else { return true }
            return hypot(pointer.x - last.x, pointer.y - last.y) > 2
        }()

        // While resting, skip frames where nothing changed: feet settled,
        // tail still, head still, tongue unchanged.
        let tongueOut = pose.tongue != nil
        let settled = (gait?.isSettled ?? true) && headLook.isSettled && !tongue.isActive && rest.isSettled
        let now = CACurrentMediaTime()
        if !force, !sim.isWalking, settled, !pointerMoved, lastRestingTongueOut == tongueOut {
            // Only breathing is moving: draw it sparingly (about 5 fps, 10 during a throat burst).
            let breathMoved = abs(pose.breath - lastDrawnBreath) > 0.01 || abs(pose.throat - lastDrawnThroat) > 0.01
            let interval = rest.isAsleep ? 0.3 : breathing.isThroatActive ? 0.09 : 0.19
            guard breathMoved, now - lastDrawTime >= interval else { return }
        }
        lastDrawTime = now
        lastDrawnBreath = pose.breath
        lastDrawnThroat = pose.throat
        lastRestingTongueOut = sim.isWalking ? nil : tongueOut
        lastDrawnPointer = pointer

        // Side view: feet on the ledge line (Phase 3 step 2); the wander's up/down movement
        // is depth, not height.
        var viewY = viewMode == .side ? (currentLedge?.y ?? simBounds.height * 0.75) : center.y
        if viewMode == .side, naturalWalk, let lane = sim.laneY, let ledgeY = currentLedge?.y {
            // During the roll the lane slides from where the lizard is on the wallpaper (just above
            // the edge) onto the edge line itself.
            viewY = lane + (ledgeY - lane) * sideBlend
        }
        // Phase 3 step 4: on a window side the whole picture is turned ±90° on screen.
        let angle = viewMode == .side ? simAngle : 0
        var screenCenter = Ledge.toScreen(CGPoint(x: center.x, y: viewY), angle: angle)
        screenCenter.y += fallDrop                     // step 5: falling
        screenCenter.x += fallAway.x
        screenCenter.y += fallAway.y

        pose.screenAngle = angle                       // the renderer turns the lizard inside the view
        // Round 2: near a corner, fold the body over it and ease the tilt to a straight profile.
        if viewMode == .side,
           let c = corners.min(by: { abs(center.x - $0.x) < abs(center.x - $1.x) }),
           abs(center.x - c.x) < 170 {
            pose.fold = (c.x - origin.x, c.sign)
            let u = min(max((abs(center.x - c.x) - 90) / 70, 0), 1)
            pose.tiltScale = u * u * (3 - 2 * u)
        }
        // Phase 4 step 4: where the body is on screen (for click-to-wake). Side view: just above the edge.
        bodyOnScreen = pose.body.map { b in
            if viewMode == .side {
                var p = Ledge.toScreen(CGPoint(x: origin.x + b.center.x, y: viewY - 5), angle: angle)
                p.x += fallAway.x; p.y += fallDrop + fallAway.y
                return p
            }
            return CGPoint(x: origin.x + b.center.x, y: origin.y + b.center.y)
        }
        let size = renderer.view.frame.size
        let shown = CGPoint(x: screenCenter.x * sizeScale, y: screenCenter.y * sizeScale)   // step 2: to screen
        renderer.view.setFrameOrigin(CGPoint(x: shown.x - size.width / 2, y: shown.y - size.height / 2))
        FrameTimings.add("pose", CACurrentMediaTime() - placeStart)
        renderer.apply(pose, simulation: sim)
        drawsSinceReport += 1
    }

    /// Side view: twice a second, find the ledges and window sides, and keep the lizard on one.
    /// It rides along when its window moves and goes to the nearest other surface when its own
    /// goes away (for now it simply appears there).
    private func updateLedge(_ sim: inout WanderSimulation, now: CFTimeInterval, bounds: CGRect) {
        guard now - lastLedgeScan >= 0.5 else { return }
        lastLedgeScan = now
        let (windows, surfaces) = scanSurfaces(bounds: bounds)
        let center = sim.spine[sim.spine.count / 2]                // surface coordinates

        if let current = currentLedge {
            // Same window (or the screen bottom), same side, still under the lizard?
            let origin = current.windowID.flatMap { id in windows.first { $0.id == id }?.frame.origin }
            var along: CGFloat = 0
            if let origin, let old = currentLedgeWindowOrigin {
                along = Ledge.toSurface(CGPoint(x: origin.x - old.x, y: origin.y - old.y), angle: current.angle).x
            }
            // (Round 2: part way over a corner counts as still on it.)
            let slack: CGFloat = corners.isEmpty ? 80 : 220
            let match = surfaces.filter { $0.windowID == current.windowID && $0.angle == current.angle }
                .min { distanceOutside(center.x + along, $0.xRange) < distanceOutside(center.x + along, $1.xRange) }
                .flatMap { distanceOutside(center.x + along, $0.xRange) < slack ? $0 : nil }
            if let match {
                if along != 0 {                     // the window moved: ride along
                    sim.shift(by: along)
                    gait?.shift(by: along)
                }
                currentLedge = match
                currentLedgeWindowOrigin = origin
            } else if !moving {
                // Step 5: its surface has gone (window closed, minimised or moved away): it drops
                // a little way, scrambling, and lands on the wallpaper below.
                startFall(&sim)
                return
            } else {
                currentLedge = nil
            }
        }

        if currentLedge == nil {
            let here = Ledge.toScreen(CGPoint(x: center.x, y: sim.laneY ?? center.y), angle: simAngle)
            guard let ledge = LedgeFinder.nearest(to: here, in: preferred(surfaces)) else { return }
            setSimAngle(ledge.angle, &sim)
            // Put the lizard on it (centred if it's off the end).
            let c = sim.spine[sim.spine.count / 2]
            let inset = min(80, ledge.length / 2)
            let x = min(max(c.x, ledge.xRange.lowerBound + inset), ledge.xRange.upperBound - inset)
            if x != c.x {
                sim.shift(by: x - c.x)
                gait = nil                          // feet are rebuilt under the body
            }
            sim.laneY = sim.head.y
            alignLane(&sim, to: ledge)
            currentLedge = ledge
            currentLedgeWindowOrigin = ledge.windowID.flatMap { id in windows.first { $0.id == id }?.frame.origin }
            currentLedgeWindowSize = ledge.windowID.flatMap { id in windows.first { $0.id == id }?.frame.size }
            currentLedgeLastFrame = nil
            TestControls.log("Monitor Lizard: on \(describe(ledge)) (\(Int(ledge.length)) pt long); \(surfaces.count) surfaces found")
        }
        if let ledge = currentLedge {
            // Head targets stay well inside the ends, so the turn-arounds happen on the surface.
            let inset = min(70, ledge.length / 3)
            var lo = ledge.xRange.lowerBound + inset, hi = ledge.xRange.upperBound - inset
            // Round 2: where a corner leads on to the next surface, targets may lie beyond it,
            // so the lizard sometimes walks on over the corner.
            corners = naturalWalk ? LedgeFinder.corners(of: ledge, in: surfaces, windows: windows) : []
            for c in corners {
                let reach = max(c.next.length - 70, 60)
                if c.sign > 0 { hi = c.x + reach } else { lo = c.x - reach }
            }
            sim.walkRangeX = lo...hi
        } else {
            corners = []
        }
    }

    private func placeName(_ view: LizardView) -> String {
        switch view {
        case .top:   "the wallpaper"
        case .side:  "a ledge or window side"
        case .belly: "the glass"
        }
    }

    private func describe(_ ledge: Ledge) -> String {
        if ledge.windowID == nil { return "the screen bottom at y \(Int(ledge.y))" }
        if ledge.angle == 0 { return "a window top at y \(Int(ledge.y))" }
        return ledge.angle < 0 ? "a window's left side at x \(Int(ledge.y))" : "a window's right side at x \(Int(-ledge.y))"
    }

    /// Step 5b: put the lizard's walking line just behind `ledge`'s edge (14 pt, where it walks
    /// after rolling on). In side view y is depth, so nothing moves on screen; but a roll or fall
    /// back to the wallpaper then starts right at the edge instead of sliding from wherever the
    /// line happened to be.
    private func alignLane(_ sim: inout WanderSimulation, to ledge: Ledge) {
        let want = ledge.y - 14
        let dy = want - (sim.laneY ?? sim.head.y)
        guard abs(dy) > 0.01 else { sim.laneY = want; return }
        sim.shift(by: 0, dy: dy)
        gait?.shift(by: 0, dy: dy)
        sim.laneY = want
    }

    /// Step 5: drop off a surface that has gone. Keeps drawing it against the lost surface's line
    /// while it falls and rolls (see `.falling` in `planMove`), legs scrambling.
    private func startFall(_ sim: inout WanderSimulation) {
        if let ledge = currentLedge { alignLane(&sim, to: ledge) }
        // From a window side it pushes off away from the window (its back's direction).
        let angle = currentLedge?.angle ?? 0
        fallAwayDirection = angle == 0 ? .zero : Ledge.toScreen(CGPoint(x: 0, y: -1), angle: angle)
        fallAway = .zero
        move = .falling(progress: 0)
        fallDrop = 0
        corners = []
        sim.walkRangeX = nil
        // Keep walking (scrambling) straight on while it falls.
        let ahead = CGPoint(x: sim.head.x + cos(sim.heading) * 80, y: sim.laneY ?? sim.head.y)
        sim.follow([ahead])
        TestControls.log("Monitor Lizard: its surface went away; falling")
    }

    /// Round 2: the whole lizard is over the corner: switch to the next surface's coordinates.
    /// Nothing moves on screen; the lizard just walks on.
    private func crossCorner(_ link: CornerLink, _ sim: inout WanderSimulation) {
        sim.shift(by: link.shift.x, dy: link.shift.y)
        gait?.shift(by: link.shift.x, dy: link.shift.y)
        sim.laneY = (sim.laneY ?? sim.head.y) + link.shift.y
        simAngle = link.next.angle
        currentLedge = link.next
        currentLedgeWindowSize = nil            // re-measured on the next frame (same window)
        corners = []
        sim.walkRangeX = nil
        lastLedgeScan = 0                       // corners and walking range for the new surface
        TestControls.log("Monitor Lizard: over the corner onto \(describe(link.next))")
    }

    /// Ledges and window sides on screen.
    private func scanSurfaces(bounds: CGRect) -> (windows: [ScreenWindow], surfaces: [Ledge]) {
        let windows = simWindows().filter { $0.frame.intersects(bounds) }
        let bottom = dockTop(in: bounds)
        let surfaces = LedgeFinder.ledges(windows: windows, bottomY: bottom, bounds: bounds)
            + LedgeFinder.sides(windows: windows, bounds: bounds, bottomY: bottom)
        return (windows, surfaces)
    }

    /// Test switch "Prefer window sides": choose a window side whenever there is one.
    private func preferred(_ surfaces: [Ledge]) -> [Ledge] {
        guard UserDefaults.standard.bool(forKey: Self.preferSidesKey) else { return surfaces }
        let sides = surfaces.filter(\.isWindowSide)
        return sides.isEmpty ? surfaces : sides
    }

    /// Switches the lizard's coordinates to a new angle; on screen nothing moves.
    private func setSimAngle(_ angle: CGFloat, _ sim: inout WanderSimulation) {
        let turn = -(angle - simAngle)
        simAngle = angle
        guard abs(turn) > 0.000_1 else { return }
        sim.rotate(by: turn)
        gait?.rotate(by: turn)
    }

    /// The walking area in the lizard's own coordinates.
    private func surfaceBounds(_ screenBounds: CGRect) -> CGRect {
        guard simAngle != 0 else { return screenBounds }
        let corners = [CGPoint(x: screenBounds.minX, y: screenBounds.minY), CGPoint(x: screenBounds.maxX, y: screenBounds.minY),
                       CGPoint(x: screenBounds.minX, y: screenBounds.maxY), CGPoint(x: screenBounds.maxX, y: screenBounds.maxY)]
            .map { Ledge.toSurface($0, angle: simAngle) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    // MARK: - Moving between surfaces (Phase 3 step 3)

    /// Runs one tick of the current move, starting one if the View menu asks for a different
    /// view. Returns the area the lizard may walk in this tick (wider while it goes off screen).
    private func planMove(_ sim: inout WanderSimulation, bounds: CGRect, now: CFTimeInterval,
                          deltaTime: Double) -> CGRect {
        let offScreenBounds = bounds.insetBy(dx: -320, dy: -320)
        switch move {
        case .none:
            if crossRequested, viewMode == .top, now >= quietUntil {
                crossRequested = false
                if startCrossing(&sim, bounds: bounds) { return offScreenBounds }
            }
            guard requestedView != viewMode, now >= quietUntil else { return bounds }
            switch viewMode {
            case .side:                                   // first roll back onto the wallpaper
                if let ledge = currentLedge { alignLane(&sim, to: ledge) }
                let direction: CGFloat = cos(sim.heading) >= 0 ? 1 : -1
                keepWalkingAlongLedge(&sim, direction: direction)
                move = .rolling(toSide: false, progress: 0, direction: direction)
            case .belly:                                  // first go round the edge to the wallpaper
                startOffEdge(&sim, next: .top, bounds: bounds)
            case .top:
                if requestedView == .belly {
                    startOffEdge(&sim, next: .belly, bounds: bounds)
                } else {
                    startToLedge(&sim, bounds: bounds)
                }
            }
            return moving ? offScreenBoundsIfNeeded(bounds, offScreenBounds) : bounds

        case .toLedge(let ledge, let direction):
            guard !sim.isFollowingRoute else { return bounds }
            // Lined up along the ledge, just above its edge: start rolling into the side view.
            setSimAngle(ledge.angle, &sim)               // window side: its own coordinates
            sim.laneY = sim.head.y
            currentLedge = ledge
            currentLedgeWindowOrigin = ledge.windowID.flatMap { simWindowFrame( $0)?.origin }
            currentLedgeWindowSize = ledge.windowID.flatMap { simWindowFrame( $0)?.size }
            currentLedgeLastFrame = nil
            lastLedgeScan = now
            let inset = min(70, ledge.length / 3)
            sim.levelWalking = true
            sim.walkRangeX = (ledge.xRange.lowerBound + inset)...(ledge.xRange.upperBound - inset)
            viewMode = .side
            sideBlend = 0
            keepWalkingAlongLedge(&sim, direction: direction)
            move = .rolling(toSide: true, progress: 0, direction: direction)
            TestControls.log("Monitor Lizard: rolling onto \(describe(ledge))")
            return bounds

        case .rolling(let toSide, let progress, let direction):
            let next = min(progress + deltaTime / 1.2, 1)
            let eased = CGFloat(next * next * (3 - 2 * next))
            sideBlend = toSide ? eased : 1 - eased
            if next < 1 {
                move = .rolling(toSide: toSide, progress: next, direction: direction)
            } else if toSide {
                move = .none
                sideBlend = 1
            } else {
                // Back on the wallpaper: walk out and away from the edge.
                let angle = simAngle
                viewMode = .top
                sideBlend = 1
                sim.levelWalking = false
                sim.walkRangeX = nil
                sim.laneY = nil
                setSimAngle(0, &sim)
                let offset = Ledge.toScreen(CGPoint(x: direction * 60, y: -110), angle: angle)
                let away = CGPoint(x: min(max(sim.head.x + offset.x, bounds.minX + 60), bounds.maxX - 60),
                                   y: min(max(sim.head.y + offset.y, bounds.minY + 60), bounds.maxY - 60))
                sim.follow([away])
                move = .onEdge                            // "settling": done when the route ends
            }
            return bounds

        case .offEdge(let nextView, let edge):
            let center = sim.spine[sim.spine.count / 2]
            let outside: CGFloat
            switch edge {
            case .left:   outside = bounds.minX - center.x
            case .right:  outside = center.x - bounds.maxX
            case .top:    outside = bounds.minY - center.y
            case .bottom: outside = center.y - bounds.maxY
            }
            guard outside > 75 || !sim.isFollowingRoute else { return offScreenBounds }
            // Out of sight round the edge: come back in through the same edge, on the other surface.
            viewMode = nextView
            sim = comingBackIn(through: edge, near: center, from: sim, bounds: bounds)
            gait = nil
            move = .onEdge
            TestControls.log("Monitor Lizard: coming back in on the \(nextView == .belly ? "glass" : "wallpaper")")
            return offScreenBounds

        case .onEdge:
            if !sim.isFollowingRoute { move = .none }
            return offScreenBounds

        case .crossing(let edge, let to):
            // Phase 6 step 4: walk until the middle of the body is past the shared edge, then move the
            // habitat to the other display and carry on there. Each display shows only its own part,
            // so the lizard seems to walk through the gap between them.
            let c = sim.spine[sim.spine.count / 2]
            let past: Bool
            switch edge {
            case .left:   past = c.x < bounds.minX
            case .right:  past = c.x > bounds.maxX
            case .top:    past = c.y < bounds.minY
            case .bottom: past = c.y > bounds.maxY
            }
            guard past else {
                if !sim.isFollowingRoute { move = .none }          // route lost: give up
                return offScreenBounds
            }
            guard switchDisplay(to: to, &sim) else {
                move = .onEdge                                      // the display went away: walk back
                sim.follow([CGPoint(x: bounds.midX, y: bounds.midY)])
                return offScreenBounds
            }
            let nb = simBounds
            let h = sim.head
            let inside: CGPoint
            switch edge {                                           // in through the matching edge
            case .right:  inside = CGPoint(x: nb.minX + 220, y: h.y)
            case .left:   inside = CGPoint(x: nb.maxX - 220, y: h.y)
            case .bottom: inside = CGPoint(x: h.x, y: nb.minY + 220)
            case .top:    inside = CGPoint(x: h.x, y: nb.maxY - 220)
            }
            sim.follow([inside])
            quietUntil = CACurrentMediaTime() + 8                   // looks around its new display first
            move = .onEdge
            return nb.insetBy(dx: -320, dy: -320)

        case .falling(let progress):
            let duration = 0.6
            let next = min(progress + deltaTime / duration, 1)
            let t = next * duration
            fallDrop = CGFloat(0.5 * 330 * t * t)               // ≈ 60 pt by the end
            let away = CGFloat(1 - (1 - next) * (1 - next)) * 25  // pushes off, slowing (window sides)
            fallAway = CGPoint(x: fallAwayDirection.x * away, y: fallAwayDirection.y * away)
            let eased = CGFloat(next * next * (3 - 2 * next))
            sideBlend = 1 - eased                               // rolls onto its back… onto the wallpaper
            if next < 1 {
                move = .falling(progress: next)
                return bounds.insetBy(dx: -4000, dy: -4000)
            }
            // Landed: on the wallpaper, in top view, where it fell to.
            viewMode = .top
            sideBlend = 1
            sim.levelWalking = false
            sim.walkRangeX = nil
            sim.laneY = nil
            setSimAngle(0, &sim)
            // Top view: the view sits on the lizard's centre; carry the drop into its position.
            let landed = CGPoint(x: fallAway.x, y: fallDrop + fallAway.y)
            fallDrop = 0
            fallAway = .zero
            sim.shift(by: landed.x, dy: landed.y)
            gait?.shift(by: landed.x, dy: landed.y)
            quietUntil = CACurrentMediaTime() + 8              // stays on the wallpaper a while

            currentLedge = nil
            currentLedgeWindowOrigin = nil
            corners = []
            move = .none
            TestControls.log("Monitor Lizard: landed on the wallpaper")
            return bounds
        }
    }

    private func offScreenBoundsIfNeeded(_ bounds: CGRect, _ wide: CGRect) -> CGRect {
        if case .offEdge = move { return wide }
        if case .crossing = move { return wide }
        return bounds
    }

    /// Top view: head for the nearest ledge or window side, lining up along it just outside its edge.
    private func startToLedge(_ sim: inout WanderSimulation, bounds: CGRect) {
        let (_, surfaces) = scanSurfaces(bounds: bounds)
        // Phase 4: choosing for itself, it picks any surface (nearer ones more likely);
        // chosen from the View menu, it takes the nearest.
        let candidates = preferred(surfaces)
        let pick = autoChoose
            ? LedgeFinder.choose(near: sim.head, in: candidates, random: Double.random(in: 0..<1))
            : LedgeFinder.nearest(to: sim.head, in: candidates)
        guard let ledge = pick else {
            // Step 5c: nowhere to climb: stay on the wallpaper and look again in a few seconds
            // (switching straight to the side view made it jump).
            quietUntil = CACurrentMediaTime() + 4
            return
        }
        let inset = min(110, ledge.length / 2.5)
        let lo = ledge.xRange.lowerBound + inset, hi = ledge.xRange.upperBound - inset
        let here = Ledge.toSurface(sim.head, angle: ledge.angle)
        let x = min(max(here.x, lo), hi)
        let direction: CGFloat = x < (lo + hi) / 2 ? 1 : -1      // then walk toward the middle
        let lane = ledge.y - 14                                  // near feet right at the edge
        let approach = Ledge.toScreen(CGPoint(x: x - direction * 50, y: lane), angle: ledge.angle)
        let aligned = Ledge.toScreen(CGPoint(x: x + direction * 20, y: lane), angle: ledge.angle)
        sim.follow([approach, aligned])
        move = .toLedge(ledge, direction: direction)
        TestControls.log("Monitor Lizard: heading for \(describe(ledge))")
    }

    /// While rolling, keep the lizard walking steadily along the ledge.
    private func keepWalkingAlongLedge(_ sim: inout WanderSimulation, direction: CGFloat) {
        guard let range = sim.walkRangeX ?? currentLedge.map({ $0.xRange }) else { return }
        let x = min(max(sim.head.x + direction * 120, range.lowerBound), range.upperBound)
        sim.follow([CGPoint(x: x, y: sim.laneY ?? sim.head.y)])
    }

    /// Walk off the nearest screen edge (round the edge of the display, to the other surface).
    private func startOffEdge(_ sim: inout WanderSimulation, next: LizardView, bounds: CGRect) {
        let h = sim.head
        let distances: [(ScreenEdge, CGFloat)] = [(.left, h.x - bounds.minX), (.right, bounds.maxX - h.x),
                                                  (.top, h.y - bounds.minY - 30), (.bottom, bounds.maxY - h.y)]
        // Phase 6 step 4: never round an edge shared with another display (it would look like crossing).
        let shared = sharedScreenEdges()
        let edge = (distances.filter { !shared.contains($0.0) }.min { $0.1 < $1.1 }
                    ?? distances.min { $0.1 < $1.1 }!).0
        let exit: CGPoint
        switch edge {
        case .left:   exit = CGPoint(x: bounds.minX - 220, y: h.y)
        case .right:  exit = CGPoint(x: bounds.maxX + 220, y: h.y)
        case .top:    exit = CGPoint(x: h.x, y: bounds.minY - 220)
        case .bottom: exit = CGPoint(x: h.x, y: bounds.maxY + 220)
        }
        sim.follow([exit])
        move = .offEdge(next: next, edge: edge)
        TestControls.log("Monitor Lizard: going round the \(edge) edge of the screen")
    }

    /// A fresh lizard just outside `edge`, facing in, with a route back onto the screen.
    private func comingBackIn(through edge: ScreenEdge, near p: CGPoint, from old: WanderSimulation,
                              bounds: CGRect) -> WanderSimulation {
        let y = min(max(p.y, bounds.minY + 120), bounds.maxY - 120)
        let x = min(max(p.x, bounds.minX + 120), bounds.maxX - 120)
        let start: CGPoint, heading: CGFloat, inside: CGPoint
        switch edge {
        case .left:   start = CGPoint(x: bounds.minX - 20, y: y); heading = 0;          inside = CGPoint(x: bounds.minX + 200, y: y)
        case .right:  start = CGPoint(x: bounds.maxX + 20, y: y); heading = .pi;        inside = CGPoint(x: bounds.maxX - 200, y: y)
        case .top:    start = CGPoint(x: x, y: bounds.minY - 20); heading = .pi / 2;    inside = CGPoint(x: x, y: bounds.minY + 200)
        case .bottom: start = CGPoint(x: x, y: bounds.maxY + 20); heading = -.pi / 2;   inside = CGPoint(x: x, y: bounds.maxY - 200)
        }
        var sim = WanderSimulation(start: start, heading: heading, bounds: bounds.insetBy(dx: -320, dy: -320),
                                   config: old.config)
        sim.follow([inside])
        return sim
    }

    /// Every frame on a window's edge: follow that window directly (a cheap single-window
    /// query), so the lizard stays attached while you drag the window.
    private func followLedgeWindow(_ sim: inout WanderSimulation, now: CFTimeInterval) {
        guard let ledge = currentLedge, let id = ledge.windowID, let old = currentLedgeWindowOrigin,
              let frame = simWindowFrame( id) else { return }
        // Phase 6 step 4: its window was moved onto another display: it's gone from this one.
        if !simBounds.contains(CGPoint(x: frame.midX, y: frame.midY)) {
            if !moving { startFall(&sim) }
            return
        }
        if let size = currentLedgeWindowSize {
            if frame.width < size.width * 0.75 || frame.height < size.height * 0.75 {
                // Step 5b: shrinking fast (minimising to the Dock, or closing): don't ride along, drop.
                if !moving { startFall(&sim) }
                return
            }
        } else {
            currentLedgeWindowSize = frame.size
        }
        if let last = currentLedgeLastFrame, last != frame, NSEvent.pressedMouseButtons & 1 == 0 {
            // Step 5f: the window moved or changed size with no mouse button held: that's the system
            // animating it (minimising, maximising, closing, tiling), not you dragging it. Drop off now
            // (riding along for the first frames of a minimise looked like a sudden skip).
            if !moving { startFall(&sim) }
            return
        }
        if let last = currentLedgeLastFrame {
            // Step 5c: a sudden change in one frame is the system animating the window (minimising
            // toward the Dock, maximising or restoring), not you dragging it: drop off at once.
            let sizeJump = abs(frame.width - last.width) > last.width * 0.08
                || abs(frame.height - last.height) > last.height * 0.08
            let moveJump = hypot(frame.minX - last.minX, frame.minY - last.minY) > 80
            if sizeJump || moveJump {
                if !moving { startFall(&sim) }
                return
            }
        }
        currentLedgeLastFrame = frame
        let delta = CGPoint(x: frame.minX - old.x, y: frame.minY - old.y)
        guard delta != .zero else { return }
        let d = Ledge.toSurface(delta, angle: ledge.angle)       // along the edge (x) and across it (y)
        sim.shift(by: d.x)
        gait?.shift(by: d.x)
        currentLedge = Ledge(y: ledge.y + d.y,
                             xRange: (ledge.xRange.lowerBound + d.x)...(ledge.xRange.upperBound + d.x),
                             windowID: id, angle: ledge.angle)
        currentLedgeWindowOrigin = frame.origin
        if let r = sim.walkRangeX { sim.walkRangeX = (r.lowerBound + d.x)...(r.upperBound + d.x) }
        lastWindowMove = now
        movedThisTick = true
        lastLedgeScan = 0                       // round 2: refresh corners for the new position
    }

    private func distanceOutside(_ x: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
        max(range.lowerBound - x, 0) + max(x - range.upperBound, 0)
    }

    /// The screen bottom, or the top of the Dock when it's at the bottom (habitat coordinates).
    private func dockTop(in bounds: CGRect) -> CGFloat {
        guard let screen = container.window?.screen ?? NSScreen.screens.first else { return bounds.maxY - 2 }
        let dockHeight = max(screen.visibleFrame.minY - screen.frame.minY, 0) / sizeScale
        return bounds.maxY - dockHeight - 2
    }

    /// Twice a second: check the windows, drop a route whose window moved or closed,
    /// and start a new route along the nearest window when the lizard is free.
    private func updateEdgeRoute(_ sim: inout WanderSimulation, now: CFTimeInterval, bounds: CGRect) {
        // Twice a second: re-read the windows; drop a route whose window moved or closed.
        if now - lastWindowScan >= 0.5 {
            lastWindowScan = now
            windows = simWindows().filter { $0.frame.intersects(bounds) }
            sim.obstacles = windows.map(\.frame)
            if let followed = followedWindow, sim.isFollowingRoute,
               windows.first(where: { $0.id == followed.id })?.frame != followed.frame {
                sim.follow([])
                followedWindow = nil
            }
        }

        // Every frame: when free, start the next route at the nearest window corner,
        // so it carries on around the window instead of crossing behind it.
        guard !sim.isFollowingRoute, sim.isWalking else { return }
        let head = sim.head
        let nearest = windows.sorted {
            EdgePlanner.distance(from: head, to: $0.frame) < EdgePlanner.distance(from: head, to: $1.frame)
        }
        for window in nearest.prefix(3) {
            if let route = edgePlanner.plan(around: window.frame, in: bounds, startNear: head) {
                sim.follow(route)
                followedWindow = window
                return
            }
        }
    }

    // MARK: - Small actions (Phase 4 step 5)

    /// Tail lash, ground scratching and the stretch's reaching front feet, worked on the pose.
    private func applySmallActions(to pose: inout LizardPose) {
        let n = pose.body.count
        func forward(at i: Int) -> CGPoint {
            let a = pose.body[max(i - 1, 0)].center, b = pose.body[min(i + 1, n - 1)].center
            let d = hypot(a.x - b.x, a.y - b.y)
            return d > 0.001 ? CGPoint(x: (a.x - b.x) / d, y: (a.y - b.y) / d) : CGPoint(x: 1, y: 0)
        }
        if rest.whipStrength > 0, n > 4 {
            // Round 3 (developer): a wag like the walking tail: a wave running down the tail toward
            // the tip, so the tail flexes as it swings (it was one stiff sweep).
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n - 1)
                guard t > 0.45 else { continue }
                let u = (t - 0.45) / 0.55
                let f = forward(at: i)
                // Round 2: side view sees the wag end-on (toward and away from the viewer, at a
                // 20° tilt), so it's made ~2.5× bigger there to read.
                let size: CGFloat = viewMode == .side ? 30 : 12
                let w = size * rest.whipStrength * u * sin(rest.whipPhase - u * 3.2)
                pose.body[i].center.x += -f.y * w
                pose.body[i].center.y += f.x * w
            }
        }
        let shoulder = forward(at: 2)
        if let k = rest.scratchLeg, k < pose.legs.count {
            pose.legs[k].foot.x += shoulder.x * rest.scratchForward
            pose.legs[k].foot.y += shoulder.y * rest.scratchForward
            pose.legs[k].lift = max(pose.legs[k].lift, rest.scratchLift)
        }
        if pose.stand > 0.001, pose.legs.count == 4 {
            // Stretch: front feet reach forward, back feet push back a little.
            let hips = forward(at: 6)
            for k in 0..<4 {
                let d = k < 2 ? 4 * pose.stand : -2.5 * pose.stand
                let f = k < 2 ? shoulder : hips
                pose.legs[k].foot.x += f.x * d
                pose.legs[k].foot.y += f.y * d
            }
        }
    }

    // MARK: - Click-to-wake (Phase 4 step 4)

    /// Takes clicks only while the pointer is over a resting, basking or sleeping lizard; otherwise
    /// every click passes through to the desktop as before.
    private func updateClickable(_ sim: WanderSimulation) {
        guard let view = container as? HabitatView, let window = container.window else { return }
        let enabled = UserDefaults.standard.object(forKey: Self.clickToWakeKey) as? Bool ?? true
        var over = false
        if enabled, !moving, !reduceMotionSleep, !sim.isWalking || rest.holdsStill, rest.activity != .startle,
           pendingHurry == nil, let p = pointerLocation() {
            over = bodyOnScreen.contains { hypot($0.x - p.x, $0.y - p.y) < 12 }
        }
        if view.takesClicks != over {
            view.takesClicks = over
            window.ignoresMouseEvents = !over
        }
    }

    private func lizardClicked() {
        guard var sim = simulation, let pointer = pointerLocation() else { return }
        let now = CACurrentMediaTime()
        switch rest.activity {
        case .bask, .sleep:
            // Startled: jolts up, head high, then hurries off before settling into its prowl.
            TestControls.log("Monitor Lizard: clicked: startled")
            rest.startle()
            pendingHurry = pointer
        default:
            // Resting or looking around: turns to look at the pointer, flicks its tongue, walks on.
            TestControls.log("Monitor Lizard: clicked: takes a look")
            rest.interrupt()
            tongue.flickSoon()
            noticeUntil = now + 1.6
            noticeHeld = true
            sim.holdRest()
        }
        simulation = sim
        (container as? HabitatView)?.takesClicks = false
        container.window?.ignoresMouseEvents = true
    }

    /// Hurry away from `pointer`: along the surface on a ledge, otherwise straight away from it.
    private func hurryAway(from pointer: CGPoint, _ sim: inout WanderSimulation) {
        if restHeld { sim.endRest(); restHeld = false }
        sim.endRest()
        if viewMode == .side, let range = sim.walkRangeX {
            let here = Ledge.toSurface(pointer, angle: simAngle)
            let direction: CGFloat = here.x < sim.head.x ? 1 : -1
            let x = min(max(sim.head.x + direction * 140, range.lowerBound), range.upperBound)
            sim.follow([CGPoint(x: x, y: sim.laneY ?? sim.head.y)])
        } else {
            let center = sim.spine[sim.spine.count / 2]
            var d = CGPoint(x: center.x - pointer.x, y: center.y - pointer.y)
            let len = max(hypot(d.x, d.y), 1)
            d = CGPoint(x: d.x / len, y: d.y / len)
            // Mostly the way it's facing, turned away from the pointer.
            let facing = CGPoint(x: cos(sim.heading), y: sin(sim.heading))
            var go = CGPoint(x: d.x + facing.x * 0.6, y: d.y + facing.y * 0.6)
            let g = max(hypot(go.x, go.y), 0.01)
            go = CGPoint(x: go.x / g, y: go.y / g)
            let b = simBounds.insetBy(dx: 80, dy: 80)
            let target = CGPoint(x: min(max(sim.head.x + go.x * 180, b.minX), b.maxX),
                                 y: min(max(sim.head.y + go.y * 180, b.minY), b.maxY))
            sim.follow([target])
        }
    }

    /// The mouse pointer in the habitat's coordinates (y down), or nil if unavailable.
    private func pointerLocation() -> CGPoint? {
        guard let window = container.window else { return nil }
        let inWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let p = container.convert(inWindow, from: nil)
        return CGPoint(x: p.x / sizeScale, y: p.y / sizeScale)      // step 2: lizard units
    }

    // MARK: - Size (Phase 5 step 2)

    /// The habitat in lizard units.
    private var simBounds: CGRect {
        let b = container.bounds
        return CGRect(x: b.minX / sizeScale, y: b.minY / sizeScale, width: b.width / sizeScale, height: b.height / sizeScale)
    }

    private func simRect(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX / sizeScale, y: r.minY / sizeScale, width: r.width / sizeScale, height: r.height / sizeScale)
    }

    /// Windows on the lizard's display (Phase 6 step 4: window lists use the whole desktop's
    /// coordinates; a window belongs to the display that holds its middle).
    private func simWindows() -> [ScreenWindow] {
        let b = container.bounds
        return WindowScanner.normalWindows().compactMap { w in
            let f = w.frame.offsetBy(dx: -displayOrigin.x, dy: -displayOrigin.y)
            guard b.contains(CGPoint(x: f.midX, y: f.midY)) else { return nil }
            return ScreenWindow(id: w.id, frame: simRect(f))
        }
    }

    private func simWindowFrame(_ id: Int) -> CGRect? {
        WindowScanner.frame(ofWindow: id).map { simRect($0.offsetBy(dx: -displayOrigin.x, dy: -displayOrigin.y)) }
    }

    // MARK: - Multiple displays (Phase 6 step 4)

    /// The lizard has decided to go to another display (acted on once it's free, on the wallpaper).
    private var crossRequested = false
    /// The lizard's display's top-left in window-list coordinates.
    private var displayOrigin: CGPoint = .zero

    private var displayID: UInt32 {
        if let id = Displays.currentID { return id }
        return container.window?.screen.map(Displays.id(of:)) ?? Displays.layout.primary?.id ?? 0
    }

    /// Ways onto other displays, in lizard units (none if the setting is "Main display only").
    private func simCrossings() -> [DisplayLayout.Crossing] {
        guard Displays.allowsAll else { return [] }
        return Displays.layout.crossings(from: displayID).map {
            .init(edge: $0.edge, range: ($0.range.lowerBound / sizeScale)...($0.range.upperBound / sizeScale), to: $0.to)
        }
    }

    private func sharedScreenEdges() -> Set<ScreenEdge> {
        Set(Displays.layout.sharedEdges(of: displayID).map { edge -> ScreenEdge in
            switch edge {
            case .left: .left
            case .right: .right
            case .top: .top
            case .bottom: .bottom
            }
        })
    }

    /// Top view: walk to a point on a shared edge (well inside the shared stretch) and through it.
    private func startCrossing(_ sim: inout WanderSimulation, bounds: CGRect) -> Bool {
        guard let cross = simCrossings().randomElement() else { return false }
        let h = sim.head
        let inset = min(100, (cross.range.upperBound - cross.range.lowerBound) / 2)
        let lo = cross.range.lowerBound + inset, hi = cross.range.upperBound - inset
        let along: CGFloat
        switch cross.edge {
        case .left, .right: along = min(max(h.y, lo), hi)
        case .top, .bottom: along = min(max(h.x, lo), hi)
        }
        let approach: CGPoint, exit: CGPoint
        switch cross.edge {
        case .left:   approach = CGPoint(x: bounds.minX + 150, y: along); exit = CGPoint(x: bounds.minX - 220, y: along)
        case .right:  approach = CGPoint(x: bounds.maxX - 150, y: along); exit = CGPoint(x: bounds.maxX + 220, y: along)
        case .top:    approach = CGPoint(x: along, y: bounds.minY + 150); exit = CGPoint(x: along, y: bounds.minY - 220)
        case .bottom: approach = CGPoint(x: along, y: bounds.maxY - 150); exit = CGPoint(x: along, y: bounds.maxY + 220)
        }
        sim.follow([approach, exit])
        move = .crossing(edge: cross.edge, to: cross.to)
        TestControls.log("Monitor Lizard: heading for the \(cross.edge) edge to cross to display \(cross.to)")
        return true
    }

    /// Moves the habitat to display `id`, keeping the lizard where it is on the desktop.
    private func switchDisplay(to id: UInt32, _ sim: inout WanderSimulation) -> Bool {
        guard let screen = Displays.screen(id), let window = container.window else { return false }
        let off = Displays.layout.offset(from: displayID, to: id)
        window.setFrame(screen.frame, display: false)
        Displays.currentID = id
        refreshDisplayOrigin()
        sim.shift(by: off.x / sizeScale, dy: off.y / sizeScale)
        gait?.shift(by: off.x / sizeScale, dy: off.y / sizeScale)
        forgetSurroundings()
        sim.obstacles = []
        TestControls.log("Monitor Lizard: crossed to display \(id)")
        return true
    }

    private func refreshDisplayOrigin() {
        displayOrigin = Displays.layout.quartzOrigin(of: displayID)
    }

    /// Windows, surfaces and corners belong to the old display.
    private func forgetSurroundings() {
        windows = []
        followedWindow = nil
        currentLedge = nil
        currentLedgeWindowOrigin = nil
        currentLedgeWindowSize = nil
        currentLedgeLastFrame = nil
        corners = []
        lastWindowScan = 0
        lastLedgeScan = 0
    }

    /// Displays were added, removed or rearranged, or the Displays setting changed. If the lizard's
    /// display is gone (or no longer allowed), it walks back in on the main display.
    func displaysChanged() {
        guard let window = container.window else { return }
        let layout = Displays.layout
        let here = Displays.currentID ?? layout.primary?.id
        let allowed = Displays.allowsAll || here == layout.primary?.id
        if let here, allowed, let screen = Displays.screen(here) {
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            refreshDisplayOrigin()
            return
        }
        guard let main = NSScreen.screens.first else { return }
        window.setFrame(main.frame, display: true)
        Displays.currentID = Displays.id(of: main)
        refreshDisplayOrigin()
        crossRequested = false
        guard let old = simulation else { return }
        let bounds = simBounds
        // In through the edge nearest where the other display was (or the left edge).
        let edge = sharedScreenEdges().first ?? .left
        rest.cancel()
        restHeld = false
        noticeHeld = false
        pendingHurry = nil
        viewMode = .top
        requestedView = .top
        sideBlend = 1
        fallDrop = 0
        fallAway = .zero
        simAngle = 0
        forgetSurroundings()
        simulation = comingBackIn(through: edge, near: CGPoint(x: bounds.midX, y: bounds.midY), from: old, bounds: bounds)
        gait = nil
        move = .onEdge
        TestControls.log("Monitor Lizard: its display went away; walking back in on the main display")
    }

    /// Picks up a new size from the setting. The lizard keeps its place on screen: its coordinates
    /// are rescaled, its feet rebuilt under it, and its surface found again on the next scan.
    /// Waits while it's moving between places or falling.
    private func applySizeSetting() {
        let stored = UserDefaults.standard.object(forKey: Self.sizeKey) as? Double ?? 1
        let wanted = CGFloat(min(max(stored, 0.5), 1.5))
        guard abs(wanted - sizeScale) > 0.001, !moving else { return }
        if var sim = simulation {
            // Round 2: everything keeps its place relative to the lizard, so nothing jumps: the
            // feet move with the body's middle; its surface and corners are rescaled, not found
            // again (re-finding them pulled it back from part way over a corner).
            let f = sizeScale / wanted
            let c = sim.spine.count / 2
            let middle = sim.spine[c]
            sim.scale(by: f)
            simulation = sim
            gait?.shift(by: sim.spine[c].x - middle.x, dy: sim.spine[c].y - middle.y)
            func sp(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * f, y: p.y * f) }
            func sl(_ l: Ledge) -> Ledge {
                Ledge(y: l.y * f, xRange: (l.xRange.lowerBound * f)...(l.xRange.upperBound * f),
                      windowID: l.windowID, angle: l.angle)
            }
            currentLedge = currentLedge.map(sl)
            corners = corners.map { CornerLink(x: $0.x * f, sign: $0.sign, next: sl($0.next), shift: sp($0.shift)) }
            currentLedgeWindowOrigin = currentLedgeWindowOrigin.map(sp)
            currentLedgeWindowSize = currentLedgeWindowSize.map { CGSize(width: $0.width * f, height: $0.height * f) }
            currentLedgeLastFrame = nil
            windows = []
            followedWindow = nil
        }
        sizeScale = wanted
        renderer.setSizeScale(wanted)
        TestControls.log("Monitor Lizard: size \(Int((wanted * 100).rounded()))%")
    }

    /// Prints the real tick and draw rates to Xcode's console every 5 seconds.
    private func reportRates(at now: CFTimeInterval) {
        ticksSinceReport += 1
        guard let lastReportTime else {
            self.lastReportTime = now
            return
        }
        let elapsed = now - lastReportTime
        guard elapsed >= 5 else { return }
        let walking = simulation?.isWalking ?? true
        // Phase 6 step 1: the whole app's CPU use over the report period (all threads, as a share
        // of one core, like Activity Monitor's % CPU), and what the lizard was doing.
        let cpuNow = Self.processCPUSeconds()
        let cpuPercent = lastReportCPU.map { (cpuNow - $0) / elapsed * 100 } ?? 0
        lastReportCPU = cpuNow
        let doing: String = {
            if walking { return "walking, \(viewMode)" }
            switch rest.activity {
            case .none: return "resting, \(viewMode)"
            case .sleep: return "asleep, \(viewMode)"
            default: return "\(rest.activity), \(viewMode)"
            }
        }()
        TestControls.log(String(format: "Monitor Lizard: CPU %.1f%% | %.1f ticks/s, %.1f frames drawn/s (asked for %.0f) | %@",
                     cpuPercent,
                     Double(ticksSinceReport) / elapsed,
                     Double(drawsSinceReport) / elapsed,
                     currentRate,
                     doing))
        TestControls.log(FrameTimings.report(over: elapsed))
        ticksSinceReport = 0
        drawsSinceReport = 0
        self.lastReportTime = now
    }

    /// CPU time (user + system, all threads) used by the app so far, in seconds.
    private static func processCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private func setFrameRate(_ rate: Float) {
        guard rate != currentRate, let displayLink else { return }
        currentRate = rate
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
    }

    private static func makeRenderer(for kind: RendererKind) -> any LizardRendering {
        switch kind {
        case .canvas2D:    Lizard2DRenderer()
        case .realityView: LizardRealityRenderer()
        case .arView:      LizardARRenderer()
        case .manual3D:    LizardManualRenderer()
        case .realModel:   LizardManualRenderer(scene: RealLizardModel())
        }
    }
}
