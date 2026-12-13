import Foundation
import simd

/// An overlay owned by the idle timeline, not by the contact classifier or the window.
struct MouthPose: Equatable {
    var pout = 0.0
    var opening = 0.0
    var cheeks = 0.0
    static let rest = MouthPose()

    func scaled(_ amount: Double) -> Self {
        Self(pout: pout * amount, opening: opening * amount, cheeks: cheeks * amount)
    }
}

struct MouthMotion {
    enum Gesture: CaseIterable { case pout, blow }
    private struct Phrase {
        let kind: Gesture
        let start: Double
        let duration: Double
        let strength: Double
    }

    private var random: MotionRandom
    private var phrase: Phrase?
    private var next = Double.infinity
    private var nextKind: Gesture
    private var releases = 0
    private var lastKind: Gesture?
    private var sameKindCount = 0
    private var wasEnabled = false
    private var previousTime: Double?
    private var last = MouthPose.rest
    private var fadePose = MouthPose.rest
    private var fadeStart = -Double.infinity

    init(seed: UInt64) {
        var random = MotionRandom(seed: seed)
        nextKind = random.unit() < 0.5 ? .pout : .blow
        self.random = random
    }

    mutating func sample(at time: Double, enabled: Bool) -> MouthPose {
        guard time.isFinite, time >= (previousTime ?? time) else { return last }
        if time - (previousTime ?? time) > 3 {
            phrase = nil
            wasEnabled = false
            fadePose = .rest
            fadeStart = -.infinity
            last = .rest
        }
        previousTime = time
        if enabled && !wasEnabled {
            next = time + random.pick(releases == 0 ? 3.25...4.65 : 2.5...4.8)
        } else if !enabled && wasEnabled {
            fadePose = last
            fadeStart = time
            phrase = nil
            next = .infinity
        }
        wasEnabled = enabled
        if enabled && time >= next {
            let kind = nextKind
            let duration = random.pick(kind == .pout ? 1.55...1.95 : 1.85...2.35)
            phrase = Phrase(kind: kind, start: time, duration: duration, strength: random.pick(0.90...1.0))
            sameKindCount = lastKind == kind ? sameKindCount + 1 : 1
            releases += 1
            lastKind = kind
            if releases == 1 || sameKindCount >= 2 || random.unit() < 0.68 {
                nextKind = kind == .pout ? .blow : .pout
            } else {
                nextKind = kind
            }
            next = time + duration + random.pick(5.2...10.0)
        }
        if let phrase {
            let p = (time - phrase.start) / phrase.duration
            if p < 1 {
                last = Self.expression(phrase.kind, progress: p).scaled(phrase.strength)
                return last
            }
            self.phrase = nil
        }
        last = fadePose.scaled(1 - Self.ease((time - fadeStart) / 0.18))
        return last
    }

    static func expression(_ kind: Gesture, progress p: Double) -> MouthPose {
        guard p > 0, p < 1 else { return .rest }
        switch kind {
        case .pout:
            return PoutRefinement.expression(progress: p)
        case .blow:
            // One breath, not two pumps: cheeks lead, a small purse gathers the corners,
            // the aperture overtakes it, and the outer lip trails the escaping air.
            let intake = 0.72 * lobe(p, from: 0, to: 0.72, peak: 0.24, weight: 7)
            let gather = 0.35 * lobe(p, from: 0.015, to: 0.91, peak: 0.32, weight: 6.3)
            let air = lobe(p, from: 0.105, to: 1, peak: 0.48, weight: 5.2)
            return MouthPose(pout: gather, opening: air, cheeks: intake)
        }
    }

    /// An asymmetric beta-shaped arch with a single soft crest, no hard plateau and no splice at its peak.
    /// All chosen exponents exceed one so both ends meet the resting face with zero velocity.
    private static func lobe(_ time: Double, from start: Double, to end: Double, peak: Double, weight: Double) -> Double {
        guard time > start && time < end else { return 0 }
        let t = (time - start) / (end - start)
        let crest = (peak - start) / (end - start)
        return pow(t / crest, weight * crest) * pow((1 - t) / (1 - crest), weight * (1 - crest))
    }

    private static func ease(_ t: Double) -> Double {
        let p = max(0, min(1, t))
        return p * p * (3 - 2 * p)
    }
}

/// The optimized textured mesh faces +X. Colored lip/interior points measure x=0.412...0.461,
/// y=−0.099...−0.020, z=−0.048...0.057. Move the lip, tongue and rim together.
enum MouthGeometry {
    static func offset(at point: SIMD3<Float>, opening: Bool) -> SIMD3<Float> {
        if !opening { return PoutRefinement.offset(at: point) }
        let y = point.y + 0.059
        let z = point.z - 0.004
        let radius = simd_length(SIMD2(y / 0.066, z / 0.081))
        let mask =
            ramp(point.x, 0.355, 0.405) * (1 - ramp(radius, 0.69, 1.34))
            * ramp(point.y, -0.108, -0.091)
        guard mask > 0 else { return .zero }
        let corner = ramp(abs(z), 0.019, 0.064)
        let rim = ramp(point.x, 0.408, 0.452)
        // Give a little more travel to the softer lower lip, less to the corners.
        // A broad rounded pad replaces the previous strong projecting shelf in profile.
        let below = 1 - ramp(y, -0.024, 0.012)
        let centralPad = 1 - 0.66 * corner
        let forward = 0.005 + (0.010 + 0.006 * below) * rim * centralPad
        let height = y * (0.18 + 0.11 * below) - 0.002 * below - 0.0085 * corner
        return SIMD3(forward, height, -0.39 * z) * mask
    }

    private static func ramp(_ value: Float, _ lo: Float, _ hi: Float) -> Float {
        let p = min(1, max(0, (value - lo) / (hi - lo)))
        return p * p * (3 - 2 * p)
    }
}
