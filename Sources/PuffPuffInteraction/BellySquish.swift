import Foundation

/// An elastic response to verified rubbing, independent of mood and all forehead progress.
public struct BellySquishPose: Equatable, Sendable {
    /// Positive is an indentation; the release passes slightly beyond neutral once.
    public let compression: Double
    /// Positive moves the dent to the right on a front-facing fish.
    public let skew: Double
    /// The tail braces in the opposite direction to the pull.
    public let tail: Double
    public let breath: Double
    /// Rest-mesh contact in the authored fish, never normalized pad coordinates.
    public internal(set) var surfacePoint = SIMD3<Double>(0.33, -0.235, 0)
    public static let rest = Self(compression: 0, skew: 0, tail: 0, breath: 0)

    public func blending(into p: PetPose) -> PetPose {
        guard self != .rest else { return p }
        let signed: (Double) -> Double = { min(1, max(-1, $0)) }
        return PetPose(lean: signed(p.lean + skew * 0.17), gaze: p.gaze,
                       finDeflection: signed(p.finDeflection + tail),
                       eyelidClosure: min(1, p.eyelidClosure + breath * 0.24),
                       bellyCompression: max(-0.28, min(1, p.bellyCompression + compression)),
                       attention: p.attention, breathing: p.breathing, cheekPuff: p.cheekPuff)
    }

    fileprivate func scaled(_ k: Double, sigh: Double = 0) -> Self {
        Self(compression: compression * k, skew: skew * k, tail: tail * k,
             breath: max(0, breath * max(0, k) + sigh), surfacePoint: surfacePoint)
    }
}

/// Receives input-space positions (not window or fish positions), and separately the
/// topmost visible belly verdict. A drag and a pad contact use exactly the same classifier.
/// No pressure dependence, timers, deferred haptics, mood state, or extra render loop.
public struct BellySquishSession {
    private var id: Int?
    private var blocked = false
    private var spent = false
    private var lastSeen = -Double.infinity
    private var origin = SIMD2<Double>.zero
    private var anchor = SIMD2<Double>.zero
    private var anchorAt = 0.0
    private var began = 0.0
    private var length = 0.0
    private var moving = false
    private var drive = 0.0
    private var lastMotion = -Double.infinity
    private var held = BellySquishPose.rest
    private var released: (at: Double, from: BellySquishPose)?

    private var nativePress = false
    private var center = BellySquishPose.rest.surfacePoint
    private var centerTime = -Double.infinity

    public init() {}

    public mutating func rebase(_ c:TouchContact,at t:Double){
        guard id==c.identity,t.isFinite,t>=lastSeen else{return}
        anchor=SIMD2(c.x,c.y);anchorAt=t;origin=anchor;lastSeen=t;length=0;began=t
    }
    /// True only on a live, already qualified sample that reaches the tactile dip.
    /// The owner still verifies finger identity, focus/occlusion and native haptic availability.
    @discardableResult
    public mutating func consume(_ s: TouchSnapshot, isVisibleBelly: Bool, surfacePoint: SIMD3<Double>? = nil, nativeButton: Bool = false) -> Bool {
        let t = s.uptime
        guard t.isFinite, t >= lastSeen else { return false }
        if let end = s.end {
            // Some backends repeat empty frames after a lift. Leave the live spring intact.
            if end == .released && id == nil && !blocked && released != nil {
                lastSeen = t
                return false
            }
            let start = end == .released && isVisibleBelly && id != nil && !blocked ? pose(at: t) : .rest
            cancel()
            lastSeen = t
            if start != .rest { released = (t, start) }
            return false
        }
        guard let c = s.contact else { return false }
        let point = SIMD2(c.x, c.y)
        if !isVisibleBelly || (id != nil && id != c.identity) {
            cancel()
            blocked = true
        }
        guard !blocked else { lastSeen = t; return false }
        if let p = surfacePoint, p.x.isFinite && p.y.isFinite && p.z.isFinite {
            // A brief spatial low-pass follows the real triangle without jittering between vertices.
            center += (p - center) * (id == nil ? 1 : 1 - exp(-max(0,t - centerTime)/0.032))
            centerTime=t
        }
        guard let _ = id else {
            nativePress = nativeButton
            id = c.identity; origin = point; anchor = point; anchorAt = t; began = t
            lastSeen = t; released = nil
            return false
        }
        let gap = t - lastSeen
        lastSeen = t
        guard gap <= 0.24 else {
            // No proof of a continuous drag across missing input. Reacquire motion from here.
            resetMotion(point, t)
            return false
        }
        let d = point - anchor
        let step = hypot(d.x, d.y)
        guard step >= 0.0018 else { return false } // retain subthreshold *net* movement, not noise length
        let dt = t - anchorAt
        guard dt > 0 else { return false }
        // After a stationary pause the first displaced observation cannot credit the whole pause.
        let speed = step / max(0.002, min(dt, 0.14))
        guard step <= 0.12, speed <= 2.25, speed >= 0.018 else {
            resetMotion(point, t)
            return false
        }
        if t - lastMotion > 0.24, lastMotion.isFinite {
            origin = anchor; began = anchorAt; length = 0; drive = 0; moving = false; held = .rest
        }
        let previous = pose(at: t)
        anchor = point; anchorAt = t
        length += step
        if !moving {
            let net = hypot(point.x - origin.x, point.y - origin.y)
            // Alternating jitter can have considerable path length but no coherent first excursion.
            if net < 0.007 || net < 0.60 * length || t - began < 0.027 {
                if length > 0.024 && net < 0.60 * length { resetMotion(point, t) }
                return false
            }
            moving = true
            drive = min(0.06, length - step)
        }
        drive = min(0.16, drive * exp(-min(dt, 0.22) / 0.28) + step)
        let depth = min(0.88, 0.24 + 0.72 * (1 - exp(-drive / 0.043)))
        let direction = d.x / step
        // Time-based damping, so different trackpad polling rates don't retune the roll.
        let a = 1 - exp(-min(dt, 0.14) / 0.038)
        let b = 1 - exp(-min(dt, 0.14) / 0.060)
        let compression = previous.compression + (depth - previous.compression) * a
        let skew = previous.skew + (direction * depth - previous.skew) * b
        held = .init(compression: compression, skew: skew, tail: -0.40 * skew,
                     breath: compression * 0.14, surfacePoint: center)
        lastMotion = t
        if compression >= 0.39 && !spent { spent = true; return true }
        return false
    }

    public func pose(at t: Double) -> BellySquishPose {
        guard t.isFinite else { return .rest }
        if let r = released {
            let age = t - r.at
            guard age >= 0, age < 0.55 else { return .rest }
            // Release from the displayed shape, push just 20% past neutral, then dissipate.
            // Derivatives at both handoffs are zero. No second wobble and no new pulse.
            func smooth(_ t: Double) -> Double { let u=min(1,max(0,t)); return u*u*(3-2*u) }
            let gain = age < 0.235 ? 1 - 1.20*smooth(age/0.235) : -0.20*(1-smooth((age-0.235)/0.315))
            let sigh = 0.13 * max(0,r.from.compression) * pow(sin(.pi*age/0.55),2)
            return r.from.scaled(gain,sigh:sigh)
        }
        guard id != nil else { return .rest }
        let fresh = nativePress ? 1.0 : max(0,min(1,1-(t-lastSeen-0.085)/0.225))
        guard fresh > 0 else { return .rest }
        if !moving {
            guard nativePress, t > began else { return .rest }
            let u=min(1,(t-began)/0.105)
            return .init(compression: 0.30*u*u*(3-2*u), skew:0, tail:0, breath:0, surfacePoint:center)
        }
        // A verified still finger (or native button) keeps its indentation; only the
        // sideways pull relaxes. Losing the raw stream still fades to neutral.
        let relaxed = max(0,min(1,(t-lastMotion-0.065)/0.25))
        let ease=relaxed*relaxed*(3-2*relaxed)
        let k=1-0.62*ease
        return BellySquishPose(compression:held.compression*(1-0.25*ease),skew:held.skew*k,
                               tail:held.tail*k,breath:held.breath*(1-0.25*ease),surfacePoint:center).scaled(fresh)
    }

    /// Hard cancellation (ownership loss, drag arbitration, etc.) never springs or breathes.
    public mutating func cancel() { self = Self() }

    private mutating func resetMotion(_ point: SIMD2<Double>, _ t: Double) {
        origin = point; anchor = point; began = t; anchorAt = t; length = 0
        lastMotion = -.infinity; moving = false; drive = 0; held = .rest
    }
}
