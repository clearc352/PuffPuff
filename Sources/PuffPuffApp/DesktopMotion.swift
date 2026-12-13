import Foundation
import PuffPuffInteraction

/// One timeline for the image, the hit-tested model and the window. No event is queued during contact.
struct DesktopMotion {
    struct Appearance: Equatable {
        var origin: CGPoint
        var heading = 0.0
        // The authored neutral mesh has a +12° yaw; keep camera and picker agreement.
        var facingYaw = IdleFacing.authoredYaw
        var skinYawOffset = 0.0
        var displayHeading: Double {heading + facingYaw - IdleFacing.authoredYaw + skinYawOffset}
        var hoverX = 0.0
        var mouth = MouthPose.rest
        var pose = PetPose.rest
        var idleBody = ExhaleBodyFrame.neutral
    }

    struct Timing {
        var peekWait = 9.0...24.0
        // Setting a fixed cadence also overrides the early trip (deterministic tests/previews).
        var swimWait: ClosedRange<Double>? = nil
        var turnWait = 45.0...75.0
        var recoveryWait = 5.0...8.0
        var swimDuration = 2.8
        var turnDuration = 5.0
    }

    enum Activity { case idle, peek, swim, turn, contact, settle }
    private enum Action: CaseIterable { case peek, swim, turn }
    private enum Phase {
        case idle
        case peek(start: Double, duration: Double, angle: Double)
        case dance(IdleDance, start: Double)
        case swim(SwimPath, start: Double)
        case contact
        case settle(from: Appearance, start: Double, duration: Double)
    }

    private let timing: Timing
    private var random: MotionRandom
    private var rhythms: IdleRhythms
    private var facing: IdleFacing
    private var hover: IdleHover
    private var accents: IdleAccents
    private var mouth: MouthMotion
    private var deadlines: [Action: Double] = [:]
    private var coast: (SwimPath.Rail,Double)?
    private var entryBody = ExhaleBodyFrame.neutral
    private var entryAt = -Double.infinity
    private var frozenBody = ExhaleBodyFrame.neutral
    private var pettingEntry: (pose: PetPose, at: Double)?
    private var recoveringFromPetting = false
    private var skinFacingAnchor: Double?
    private var skinFacingRelease: (time:Double, offset:Double)?
    private var keepsSkinOriginForPath = false
    private var quietUntil: Double
    private var phase = Phase.idle
    private var limits: CGRect
    private var lastFrame: Double
    private let beganAt: Double
    private(set) var appearance: Appearance

    init(
        origin: CGPoint, limits: CGRect, at time: Double, timing: Timing = Timing(),
        seed: UInt64 = .random(in: UInt64.min...UInt64.max)
    ) {
        self.timing = timing
        self.limits = limits
        beganAt = time
        lastFrame = time
        quietUntil = time
        random = MotionRandom(seed: seed)
        rhythms = IdleRhythms(at: time, seed: seed ^ 0xF177_BA55)
        facing = IdleFacing(seed: seed ^ 0x6BE7_344D_C622_0341)
        hover = IdleHover(seed: seed ^ 0x4139_D825)
        accents = IdleAccents(seed: seed ^ 0xBAD6_E559)
        mouth = MouthMotion(seed: seed ^ 0xD088_5FF1)
        appearance = Appearance(origin: Self.clamped(origin, to: limits), facingYaw: facing.yaw)
        scheduleAll(after: time)
    }

    var activity: Activity {
        switch phase {
        case .idle: .idle
        case .peek: .peek
        case .dance: .turn
        case .swim: .swim
        case .contact: .contact
        case .settle: .settle
        }
    }

    @discardableResult
    mutating func interrupt() -> Bool {
        guard activity != .contact else { return false }
        frozenBody = appearance.idleBody
        // A committed drag, raw rub or other exclusive interaction owns the pose again.
        appearance.heading += appearance.skinYawOffset
        appearance.skinYawOffset = 0
        skinFacingAnchor = nil; skinFacingRelease = nil; keepsSkinOriginForPath = false
        coast = nil
        phase = .contact
        hover.freeze()
        return true
    }

    /// Transfer the published transform, including the interrupted sigh, before the next display tick.
    /// This is not a native skin hold: autonomous turns and hover cannot move the contact patch.
    mutating func beginPetting(at time: Double, sigh: inout IdleSigh) {
        interrupt()
        frozenBody = sigh.transferBody(frozenBody, at: time)
        appearance.idleBody = frozenBody
        pettingEntry = (appearance.pose, time)
        recoveringFromPetting = true
    }

    mutating func followGrab(to origin: CGPoint) {
        guard activity == .contact else { return }
        recoveringFromPetting = false
        appearance.origin = origin
    }

    mutating func updateLimits(_ limits: CGRect, at time: Double, resizedOrigin: CGPoint? = nil) {
        guard limits != self.limits || resizedOrigin != nil else { return }
        self.limits = limits
        appearance.origin = Self.clamped(resizedOrigin ?? appearance.origin, to: limits)
        if activity != .contact && activity != .idle {
            settle(at: time)
        }
    }

    mutating func advance(at time: Double, contactPose: PetPose?, isReleasing: Bool = false,
                          skinHeld: Bool = false, petting: Bool = false) {
        guard time.isFinite, time >= lastFrame else { return }
        if !petting { pettingEntry = nil }
        let pin = skinHeld && contactPose == nil && pettingEntry == nil
        let originBeforeFrame = appearance.origin
        if pin && skinFacingAnchor == nil {
            skinFacingAnchor = appearance.displayHeading
            skinFacingRelease = nil
        } else if pin {
            // Reacquiring during recovery starts from the presently displayed angle.
            if skinFacingRelease != nil { skinFacingAnchor = appearance.displayHeading }
            skinFacingRelease = nil
        } else if skinFacingAnchor != nil && skinFacingRelease == nil {
            skinFacingRelease = (time, appearance.skinYawOffset)
        }
        if pin && (activity == .swim || activity == .turn) { keepsSkinOriginForPath = true }
        defer {
            if keepsSkinOriginForPath {
                // The existing fin/body timeline keeps playing. A path begun before the
                // press must not move the window under the pointer or jump at release.
                appearance.origin = originBeforeFrame
                coast = nil
                if activity != .swim && activity != .turn { keepsSkinOriginForPath = false }
            }
            appearance.skinYawOffset = 0
            if let anchor = skinFacingAnchor {
                let delta = anchor - appearance.displayHeading
                let smallTurn = -0.085 * sin(delta)
                let anchoredDelta = atan2(sin(delta),cos(delta)) + smallTurn
                if let release = skinFacingRelease {
                    let weight = 1 - Self.ease(Self.unit((time - release.time) / 0.38))
                    if weight > 0 { appearance.skinYawOffset = release.offset * weight }
                    else { skinFacingAnchor = nil; skinFacingRelease = nil }
                } else { appearance.skinYawOffset = anchoredDelta }
            }
        }
        // When the run loop was suspended, don't perform a burst of overdue idle actions on return.
        if time - lastFrame > 8, activity != .contact, activity != .settle {
            phase = .idle
            appearance.heading = 0
            appearance.hoverX = 0
            hover.freeze()
            scheduleAll(after: time)
        }
        let dt = time - lastFrame
        lastFrame = time
        let elapsed = time - beganAt
        let base = rhythms.sample(at: time, elapsed: elapsed)
        let accent = accents.sample(at: elapsed, enabled: activity == .idle && contactPose == nil)
        appearance.mouth = mouth.sample(
            at: elapsed, enabled: activity == .idle && contactPose == nil && !isReleasing && !accents.reservesCheeks(at: elapsed)
                && time >= quietUntil)
        // A contact or release is already seeded from the displayed composite. Don't add it a second time.
        let idle = (activity == .contact || activity == .settle) ? base : Self.composing(base, accent)

        if let entry = pettingEntry {
            // Only transform-bearing channels stay parked. Ease a half-finished blink or
            // a mid-kick fin into the still-running rhythms instead of pinning either one.
            let p = entry.pose
            let u = Self.ease(Self.unit((time - entry.at) / 0.18))
            appearance.pose = PetPose(
                lean: p.lean, gaze: p.gaze,
                finDeflection: p.finDeflection + (base.finDeflection - p.finDeflection) * u,
                eyelidClosure: p.eyelidClosure + (base.eyelidClosure - p.eyelidClosure) * u,
                bellyCompression: p.bellyCompression, attention: p.attention,
                breathing: base.breathing, cheekPuff: p.cheekPuff * (1 - u))
            return
        }
        if let contactPose, !isReleasing {
            if activity != .contact { _ = interrupt() }
            // Freeze the displayed mesh under the finger, including the panel-internal rail reach.
            appearance.idleBody=frozenBody
            hover.freeze()
            appearance.pose = contactPose.withBreathing(idle.breathing)
            return
        }
        if activity == .contact { settle(at: time) }

        switch phase {
        case .idle:
            facing.advance(dt)
            appearance.facingYaw = facing.yaw
            appearance.hoverX = hover.sample(at: time, enabled: true, from: appearance.hoverX)
            appearance.pose = idle
            // A curious look tips the snout before the whole body floats up. Paddle and
            // cheek accents keep their original expressions and mouth reservations.
            appearance.idleBody = .init(idlePitch:-0.29*accent.attention-0.11*abs(accent.gaze)+0.085*accent.finDeflection,
                                        height:0.012*accent.attention+0.008*abs(accent.lean),
                                        stretch:0.019*accent.attention)
            guard !pin, time >= quietUntil,
                let next = Action.allCases.min(by: {
                    deadlines[$0, default: .infinity] < deadlines[$1, default: .infinity]
                }), time >= deadlines[next, default: .infinity]
            else { return }
            // Keep the chosen 45–75 s turn window when undisturbed. A small action that
            // would overlap it expires instead of making the fish do two flourishes in a row.
            if next != .turn, let turnAt = deadlines[.turn],
                turnAt - time <= max(3.2, timing.swimDuration * (next == .swim ? 2.65:1)) + 3.5
            {
                schedule(next, after: time)
            } else {
                begin(next, at: time)
            }
        case .peek(let start,let duration,let angle):
            appearance.hoverX = hover.sample(at: time, enabled: false, from: appearance.hoverX)
            let p=Self.unit((time-start)/duration), e=Self.envelope(p)
            let sign=angle<0 ? -1.0:1.0
            appearance.heading=angle*e
            appearance.idleBody = .init(idlePitch:-0.17*e,height:0.010*e,stretch:0.015*e)
            appearance.pose=pose(idle,at:time,effort:0.08*e,lean:sign*0.58*e,gaze:sign*0.34*e)
            if p>=1 {finish(at:time,idle:idle)}
        case .dance(let dance,let start):
            appearance.hoverX=hover.sample(at:time,enabled:false,from:appearance.hoverX)
            let p=Self.unit((time-start)/timing.turnDuration), frame=dance.sample(p)
            appearance.origin=frame.point
            appearance.heading=frame.heading
            appearance.pose=Self.composing(idle,frame.pose)
            let dip=Self.pulse(p,0,0.14,0.29), lift=Self.pulse(p,0.14,0.34,0.57)
            let settle=Self.pulse(p,0.48,0.68,0.94)
            appearance.idleBody = .init(idlePitch:0.19*dip-0.34*lift+0.21*settle,
                                        height:-0.009*dip+0.017*lift-0.008*settle,
                                        stretch:-0.035*dip+0.039*lift)
            if p>=1 {finish(at:time,idle:idle)}
        case .swim(let path, let start):
            appearance.hoverX = hover.sample(at: time, enabled: false, from: appearance.hoverX)
            let p=Self.unit((time-start)/(timing.swimDuration*path.durationFactor))
            let t=Self.unit((p-0.16)/0.84)
            // A small kick before departure, a strong kick followed by a shorter stroke,
            // then a long coast: temporal phase never depends on the display's frame rate.
            let u=0.63*Self.ease(Self.unit(t/0.66))+0.37*Self.ease(Self.unit((t-0.23)/0.77))
            let course=path.course(u)
            let push=Self.pulse(p,0,0.12,0.31), scull=Self.pulse(p,0.23,0.40,0.58)
            let touch=Self.pulse(u,path.contact-0.18,path.contact,path.contact+0.23)
            let rebound=Self.pulse(u,path.contact,path.contact+0.14,1)
            let engaged=Self.ease(min(1,p/0.18))*(1-Self.ease(Self.unit((p-0.79)/0.21)))
            let bank=course.x+path.direction*0.42*(1-abs(course.x))
            appearance.origin=path.point(u)
            // Allow travel direction to lead through the bank; resume the held side on arrival.
            appearance.facingYaw = facing.yaw * (1-engaged)
            appearance.heading=(0.54*course.x+0.085*path.direction*push)*engaged
            appearance.pose=pose(idle,at:time,effort:0.045*engaged,
                                 lean:(0.60*course.x+bank*(0.20*push-0.33*touch))*engaged,
                                 gaze:(0.57*course.x+0.17*path.direction*touch)*engaged,
                                 stroke:0.94*push-0.63*scull+0.81*touch-0.37*rebound)
            let reach=Self.pulse(u,path.contact-0.43,path.contact,1)*(path.rail.low ? -1.0:1.0)
                     * Self.unit((path.rail.vertical ? limits.width:limits.height)/75)
            appearance.idleBody = .init(idlePitch:
                (-0.23*course.y*engaged+0.17*push-0.09*scull+0.23*touch-0.15*rebound),
                height:0.010*scull-0.009*touch+0.012*rebound,stretch:-0.034*touch+0.023*rebound,
                lateral:path.rail.vertical ? 0.064*reach : 0,
                railLift:path.rail.vertical ? 0 : (path.rail.low ? 0.040:0.058)*reach)
            if p>=1 {finish(at:time,idle:idle)}
        case .settle(let from, let start, let duration):
            let p = Self.unit((time - start) / duration)
            hover.freeze()
            appearance.idleBody=from.idleBody.fadingIdle(toRest:Self.ease(Self.unit((time-start)/0.32)))
            appearance.hoverX = from.hoverX * (1 - Self.ease(Self.unit((time - start) / min(duration, 0.72))))
            let to = (from.heading / (2 * .pi)).rounded() * (2 * .pi)
            appearance.heading = from.heading + (to - from.heading) * Self.ease(p)
            appearance.facingYaw = from.facingYaw + (facing.yaw-from.facingYaw)*Self.ease(p)
            // The gesture layer supplies its own continuous release/tap. Independently blend the fins, blink
            // and gaze back into the current idle sample rather than delaying the body's return to front.
            let gesture =
                contactPose
                ?? from.pose.interpolated(to: .rest, fraction: Self.ease(Self.unit((time - start) / 0.30)))
            let mix = Self.ease(Self.unit((time - start) / 0.34))
            appearance.pose = PetPose(
                lean: gesture.lean, gaze: gesture.gaze,
                finDeflection: max(-1, min(1, gesture.finDeflection + idle.finDeflection * mix)),
                eyelidClosure: max(gesture.eyelidClosure, idle.eyelidClosure * mix),
                bellyCompression: gesture.bellyCompression, attention: gesture.attention,
                breathing: idle.breathing, cheekPuff: gesture.cheekPuff)
            if p >= 1, !isReleasing {
                if recoveringFromPetting {
                    // Keep future patrols, discard missed actions. No new launch-style scout
                    // and no backlog immediately after a rub.
                    let until = time + pick(timing.recoveryWait)
                    finish(at: time, idle: idle, quietThrough: until)
                    recoveringFromPetting = false
                } else {
                    finish(at: time, idle: idle)
                    quietUntil = time + pick(timing.recoveryWait)
                    scheduleAll(after: quietUntil)
                }
            }
        case .contact: break
        }
        if time-entryAt < 0.26, activity == .swim || activity == .turn || activity == .peek {
            appearance.idleBody=entryBody.mixingIdle(with:appearance.idleBody,
                t:Self.ease(Self.unit((time-entryAt)/0.26)))
        }
    }

    /// A patrol can park the entire pet behind a click-through overlay. Its rectangle
    /// is a veto for *both* input regions, even if the overlay looks transparent.
    /// Select only at the departure frame. This is not a new source of hit evidence.
    mutating func avoidSealedLanding(size: CGSize, above obstacles: [CGRect],
                                     footprint sample: () -> PettingFootprint? = { nil }) {
        guard case .swim(let path, let start) = phase, start == lastFrame,
              !obstacles.isEmpty, size.width > 0, size.height > 0 else { return }
        let destination = CGRect(origin: path.point(1), size: size)
        guard obstacles.contains(where: { $0.intersects(destination) }) else { return }
        // One bounded mesh sample only at a potentially obstructed departure.
        // Separate overlays can jointly seal the head and belly without any
        // of their individual rectangles containing even the fish, let alone the canvas.
        let footprint = sample()
        func sealed(_ frame: CGRect) -> Bool {
            obstacles.contains(where: { $0.contains(frame) }) ||
                footprint?.sealed(at: frame.origin, by: obstacles) == true
        }
        guard sealed(destination) else { return }

        // Try the opposite direction along the same rail, with the same timing,
        // rebound, normal travel and random stream. Never substitute a partly
        // obstructed landing for a clear start to rescue an optional trip.
        let alternate = path.reversingTangent()
        let landing = CGRect(origin: alternate.point(1), size: size)
        if !obstacles.contains(where: { $0.intersects(landing) }) {
            coast = (alternate.rail, alternate.direction)
            phase = .swim(alternate, start: start)
        } else if !sealed(CGRect(origin: path.start, size: size)) {
            // begin() already scheduled the next trip. No catch-up, snap or timer.
            // If we started under a cover, do not freeze the only way out.
            phase = .idle
            coast = nil
        }
    }

    private mutating func begin(_ next: Action, at time: Double) {
        entryBody=appearance.idleBody
        entryAt=time
        schedule(next, after: time)
        let direction = random.unit() < 0.5 ? -1.0 : 1.0
        switch next {
        case .peek:
            phase = .peek(start:time,duration:pick(1.1...1.75),angle:direction*pick(0.12...0.23))
        case .turn:
            phase = .dance(IdleDance(from:appearance.origin,limits:limits,direction:direction),start:time)
        case .swim:
            if let path = SwimPath.make(from: appearance.origin, limits: limits, carrying:coast, random: &random) {
                coast=(path.rail,path.direction)
                phase = .swim(path, start: time)
            }
        }
    }

    private mutating func settle(at time: Double) {
        let from = appearance.heading
        let distance = abs((from / (2 * .pi)).rounded() * (2 * .pi) - from)
        phase = .settle(from: appearance, start: time, duration: 0.36 + 0.30 * distance)
    }

    private mutating func finish(at time: Double, idle: PetPose, quietThrough: Double? = nil) {
        phase = .idle
        appearance.heading = 0
        appearance.facingYaw = facing.yaw
        appearance.pose = idle
        quietUntil = quietThrough ?? (time + pick(1.5...3.5))
        // A missed event expires; the autonomous repertoire isn't a shuffled playlist or catch-up queue.
        for action in Action.allCases where deadlines[action, default: 0] <= quietUntil {
            schedule(action, after: quietThrough ?? time)
        }
    }

    private mutating func scheduleAll(after time: Double) {
        // Starting, waking, or dropping the pet gets one early reconnaissance trip. Later
        // patrols use the regular quiet interval; shrinking the screen never replays a backlog.
        for action in Action.allCases {
            if action == .swim { deadlines[action]=time+pick(timing.swimWait ?? 3.4...7.8) }
            else { schedule(action,after:time) }
        }
    }

    private mutating func schedule(_ action: Action, after time: Double) {
        let range: ClosedRange<Double> =
            switch action {
            case .peek: timing.peekWait
            case .swim: timing.swimWait ?? 12...28
            case .turn: timing.turnWait
            }
        deadlines[action] = time + pick(range)
    }

    private mutating func pick(_ range: ClosedRange<Double>) -> Double { random.pick(range) }

    private func pose(
        _ idle: PetPose, at time: Double, effort: Double, lean: Double = 0,
        gaze: Double = 0, stroke: Double = 0
    ) -> PetPose {
        PetPose(
            lean: max(-1, min(1, idle.lean + lean)), gaze: max(-1, min(1, idle.gaze + gaze)),
            finDeflection: max(-1, min(1, idle.finDeflection + effort * sin((time - beganAt) * 9) + stroke)),
            eyelidClosure: idle.eyelidClosure, attention: idle.attention, breathing: idle.breathing,
            cheekPuff: idle.cheekPuff)
    }

    static func composing(_ base: PetPose, _ accent: PetPose) -> PetPose {
        PetPose(
            lean: max(-1, min(1, base.lean + accent.lean)), gaze: max(-1, min(1, base.gaze + accent.gaze)),
            finDeflection: max(-1, min(1, base.finDeflection + accent.finDeflection)),
            eyelidClosure: 1 - (1 - base.eyelidClosure) * (1 - Self.unit(accent.eyelidClosure)),
            bellyCompression: Self.unit(base.bellyCompression + accent.bellyCompression),
            attention: Self.unit(base.attention + accent.attention), breathing: base.breathing,
            cheekPuff: Self.unit(base.cheekPuff + accent.cheekPuff))
    }

    static func clamped(_ point: CGPoint, to limits: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, limits.minX), limits.maxX), y: min(max(point.y, limits.minY), limits.maxY)
        )
    }

    private static func pulse(_ p:Double,_ a:Double,_ peak:Double,_ end:Double)->Double {
        ease(unit((p-a)/(peak-a)))*(1-ease(unit((p-peak)/(end-peak))))
    }

    static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
    static func ease(_ p: Double) -> Double { p * p * (3 - 2 * p) }
    private static func envelope(_ p: Double) -> Double {
        if p < 0.36 { return ease(p / 0.36) }
        if p < 0.62 { return 1 }
        return 1 - ease((p - 0.62) / 0.38)
    }
}
