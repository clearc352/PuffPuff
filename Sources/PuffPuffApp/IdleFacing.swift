import Foundation

/// Absolute yaw about the straight-on view. The side is chosen *between* holds, not per frame.
struct IdleFacing {
    // Preserve the asset/picker calibration; subtract its baked-in +12° in the display transform.
    static let authoredYaw = Double.pi / 15
    private var rng: MotionRandom
    private var from: Double
    private(set) var yaw: Double
    private var target: Double
    private var hold: Double
    private var span = 0.0
    private var age = 0.0
    private var opposite: Double?
    private var allowFront = false

    init(seed: UInt64) {
        var r = MotionRandom(seed: seed)
        let side = r.unit() < 0.5 ? -1.0 : 1.0
        let v = side * r.pick(0.38...0.51)
        from = v; yaw = v; target = v; hold = r.pick(3.5...5.5)
        opposite = -side
        rng = r
    }

    mutating func advance(_ dt: Double) {
        // Paused clocks skip missed events, including the first frame after sleep.
        guard dt > 0 && dt <= 0.35 else { return }
        age += dt
        if age >= span + hold {
            age -= span + hold
            from = target
            if allowFront && rng.unit() < 0.30 {
                target = rng.pick(-0.045...0.045); hold = rng.pick(1.4...2.6)
                allowFront = false
            } else {
                // Shuffle each pair. Permits a repeated side at the pair boundary,
                // but the next near fin can never be crowded out by a lucky streak.
                let s: Double
                if let owed = opposite {s = owed; opposite = nil; allowFront = true}
                else {s = rng.unit() < 0.5 ? -1 : 1; opposite = -s; allowFront = false}
                target = s * rng.pick(0.38...0.51); hold = rng.pick(4.0...6.3)
            }
            span = 0.60 + 1.22 * abs(target-from) + rng.pick(0.02...0.22)
        }
        let p = span > 0 ? max(0, min(age / span, 1)) : 1
        let ease = p*p*p*(10+p*(-15+6*p))
        yaw = from + (target-from)*ease
    }
}
