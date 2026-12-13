import PuffPuffInteraction

/// Layered on the existing clock: these are short gestures, not another animation loop.
/// A zero-valued pose is additive identity. Breathing, periodic blinks and the panel position
/// belong to their own layers and continue independently.
struct IdleAccents {
    private enum Gesture: Int { case look, taste, paddle }

    private var random: MotionRandom
    private var kind: Gesture = .look
    private var direction = 1.0
    private var strength = 1.0
    private var start = 0.0
    private var duration = 1.0
    private var next = Double.infinity
    private var previousTime: Double?
    private var wasEnabled = false
    private var active = false
    private var first = true
    private var lastPose = PetPose.rest
    private var fadePose = PetPose.rest
    private var fadeStart = -Double.infinity

    // Mouth gestures yield to this approved double cheek swell; this query never changes its schedule.
    func reservesCheeks(at time: Double) -> Bool {
        if (active && kind == .taste) || lastPose.cheekPuff > 0.015 { return true }
        guard wasEnabled, !first, time >= next - 0.23, time < next else { return false }
        // Peek at a copy so an autonomous lip gesture can finish fading before the cheek swell
        // becomes visible. The accepted body gestures consume exactly the same random numbers.
        var forecast = random
        let index = (kind.rawValue + (forecast.unit() < 0.5 ? 1 : 2)) % 3
        return Gesture(rawValue: index) == .taste
    }

    init(seed: UInt64) {
        random = MotionRandom(seed: seed)
    }

    mutating func sample(at time: Double, enabled: Bool) -> PetPose {
        guard time.isFinite, time >= (previousTime ?? time) else { return lastPose }
        let gap = previousTime.map { time - $0 > 3.0 } ?? false
        previousTime = time
        if gap {
            // An overdue gesture is discarded after a suspended or hidden interval.
            active = false
            wasEnabled = false
            lastPose = .rest
            fadePose = .rest
        }
        if enabled && !wasEnabled {
            next = time + random.pick(first ? 0.60...1.20 : 1.3...2.9)
        } else if !enabled && wasEnabled {
            fadePose = lastPose
            fadeStart = time
            active = false
            next = .infinity
        }
        wasEnabled = enabled
        if enabled && time >= next {
            if !first {
                // Pick either of the two remaining gestures, not a fixed playlist.
                let index = (kind.rawValue + (random.unit() < 0.5 ? 1 : 2)) % 3
                kind = Gesture(rawValue: index) ?? .look
            }
            first = false
            direction = random.unit() < 0.5 ? -1 : 1
            strength = random.pick(0.85...1.0)
            duration = random.pick(kind == .look ? 1.65...2.20 : 1.15...1.65)
            start = time
            next = start + duration + random.pick(2.2...5.1)
            active = true
        }

        if enabled && active {
            let p = (time - start) / duration
            if p < 1 {
                lastPose = accented(at: p)
                return lastPose
            }
            active = false
        }
        let fade = (time - fadeStart) / 0.18
        if fade < 1 {
            lastPose = fadePose.interpolated(to: .rest, fraction: Self.ease(fade))
        } else {
            lastPose = .rest
        }
        return lastPose
    }

    private func accented(at p: Double) -> PetPose {
        switch kind {
        case .look:
            // Eyes lead, the body follows and hovers briefly, then the eyes return first.
            let eyes = Self.hold(p, 0.0, 0.19, 0.63, 0.85)
            let body = Self.hold(p, 0.10, 0.36, 0.68, 1.0)
            return PetPose(
                lean: direction * 0.82 * body * strength, gaze: direction * 0.94 * eyes * strength,
                attention: 0.34 * body)
        case .taste:
            // A full cheek swell and a smaller after-pulse, while the head stays quiet.
            let cheek = Self.hold(p, 0, 0.24, 0.34, 0.60) + 0.59 * Self.hold(p, 0.52, 0.70, 0.76, 1)
            return PetPose(
                lean: direction * 0.23 * cheek, attention: 0.31 * cheek,
                cheekPuff: 0.91 * cheek * strength)
        case .paddle:
            // Two strokes of unequal strength and spacing; the gentle bank outlasts the fins.
            let first = Self.hold(p, 0, 0.12, 0.16, 0.32)
            let rebound = Self.hold(p, 0.22, 0.34, 0.37, 0.52)
            let second = Self.hold(p, 0.51, 0.65, 0.68, 0.89)
            let bank = Self.hold(p, 0.08, 0.32, 0.59, 1)
            return PetPose(
                lean: direction * 0.62 * bank * strength, gaze: direction * 0.34 * bank,
                finDeflection: (0.93 * first - 0.52 * rebound + 0.72 * second) * strength)
        }
    }

    private static func ease(_ x: Double) -> Double {
        let u = max(0, min(1, x))
        return u * u * (3 - 2 * u)
    }

    private static func hold(
        _ p: Double, _ begin: Double, _ top: Double, _ release: Double, _ end: Double
    ) -> Double {
        ease((p - begin) / (top - begin)) * (1 - ease((p - release) / (end - release)))
    }
}
