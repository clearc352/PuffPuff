import PuffPuffInteraction

/// A visual coda, never a second action on DesktopMotion's clock. Read the completed
/// turn edge, not an absolute deadline: losing an opportunity never queues another.
struct IdleSigh {
    static let duration = 2.65
    private var random: MotionRandom
    private var first = true
    private var previous: DesktopMotion.Activity?
    private var lastAt: Double?
    private var cleanTurn = false
    private var began: Double?
    private var release: (Frame, Double)?
    private var visible = Frame()
    var isPlaying: Bool { began != nil || release != nil }

    init(seed: UInt64 = .random(in: .min ... .max)) {
        random = MotionRandom(seed: seed)
    }

    mutating func reset() {
        previous = nil
        lastAt = nil
        cleanTurn = false
        began = nil
        release = nil
        visible = Frame()
    }

    /// Sigh deformation was applied after the motion layer on the last rendered frame.
    /// Transfer that shape exactly once; let the mouth, fins and lids finish fading independently.
    mutating func transferBody(_ base: ExhaleBodyFrame, at time: Double) -> ExhaleBodyFrame {
        cleanTurn = false
        guard isPlaying else { return base }
        let body = visible.body(over: base)
        visible.tuck = 0
        visible.gather = 0
        visible.lift = 0
        began = nil
        release = (visible, time)
        return body
    }

    mutating func sample(
        at time: Double, activity: DesktopMotion.Activity, free: Bool,
        reduceMotion: @autoclosure () -> Bool = false
    ) -> Frame {
        guard time.isFinite, time >= (lastAt ?? time) else { return visible }
        let gap = time - (lastAt ?? time) > 0.35
        if gap { reset() }
        defer { previous = activity; lastAt = time }
        if activity == .turn {
            if previous != .turn { cleanTurn = previous == .idle }
            cleanTurn = cleanTurn && free
        }
        let allowed = activity == .idle && free
        if previous == .turn && allowed && cleanTurn && !reduceMotion() && (first || random.unit() < 0.48) {
            first = false
            began = time
            release = nil
        }
        if let start = began {
            if !allowed {
                // Fade the exact last published silhouette, not a newly advanced one.
                // New play, touch, blink and breathing stay live underneath the return.
                release = (visible, time)
                began = nil
            } else {
                let age = time - start
                visible = Frame.at(age)
                if age >= Self.duration { began = nil }
            }
        }
        if let (from, start) = release {
            let t = (time - start) / 0.46
            visible = from
            visible.weight *= 1 - DesktopMotion.ease(DesktopMotion.unit(t))
            if t >= 1 { release = nil; visible = Frame() }
        }
        return visible
    }

    struct Frame: Equatable {
        fileprivate var weight = 0.0
        var tuck = 0.0
        var gather = 0.0
        var lift = 0.0
        var mouth = MouthPose.rest
        var lids = 0.0
        var fins = 0.0

        static func at(_ t: Double) -> Self {
            guard t > 0 && t < IdleSigh.duration else { return Self() }
            func ramp(_ a: Double, _ b: Double) -> Double {
                DesktopMotion.ease(DesktopMotion.unit((t-a)/(b-a)))
            }
            func arch(_ a: Double, _ top: Double, _ fall: Double, _ end: Double) -> Double {
                ramp(a,top) * (1-ramp(fall,end))
            }
            // Inhale, blow, tuck and drift down. The mouth closes and fins open
            // before the belly rises again; a small overshoot lands on live breathing.
            let gather = arch(0, 0.25, 0.25, 0.52)
            let tuck = arch(0.24, 0.93, 1.15, 2.36)
            let lift = arch(1.31, 2.28, 2.28, IdleSigh.duration)
            let lips = MouthPose(pout: 0.47 * arch(0,0.30,0.33,0.82),
                                 opening: 0.97 * arch(0.13,0.49,0.53,1.04),
                                 cheeks: 0.55 * gather)
            return Self(weight: 1, tuck: tuck, gather: gather, lift: lift, mouth: lips,
                        lids: 0.77 * arch(0.20,0.69,0.77,1.28),
                        fins: 0.36 * gather - 0.68 * arch(0.33,0.89,1.06,1.61)
                            + 0.45 * arch(1.24,1.69,1.74,2.36))
        }

        func body(over base: ExhaleBodyFrame) -> ExhaleBodyFrame {
            base.sighing(tuck: tuck * weight, gather: gather * weight, lift: lift * weight)
        }

        func apply(pose: inout PetPose, mouth lips: inout MouthPose, body: inout ExhaleBodyFrame) {
            guard weight > 0 else { return }
            body = self.body(over: body)
            let accent = PetPose(finDeflection: fins * weight, eyelidClosure: lids * weight)
            pose = DesktopMotion.composing(pose, accent)
            lips.pout = max(lips.pout, mouth.pout * weight)
            lips.opening = max(lips.opening, mouth.opening * weight)
            lips.cheeks = max(lips.cheeks, mouth.cheeks * weight)
        }
    }
}
