import Foundation

/// A small bounded movement of the fish relative to its window anchor, in RealityKit metres.
/// Its independent clock never changes the window origin, swim destination or breathing phase.
struct IdleHover {
    static let maximumOffset = 0.030
    private enum Leg {
        case reset
        case crossing(from: Double, to: Double, since: Double, duration: Double)
        case waiting(at: Double, until: Double)
        case parking(from: Double, since: Double)
    }

    private var leg = Leg.reset
    private var random: MotionRandom

    init(seed: UInt64) {
        random = MotionRandom(seed: seed)
    }

    mutating func freeze() { leg = .reset }

    mutating func sample(at time: Double, enabled: Bool, from visible: Double) -> Double {
        if !enabled {
            if case .parking(let from, let since) = leg {
                return from * (1 - Self.smooth((time - since) / 0.60))
            }
            leg = .parking(from: visible, since: time)
            return visible
        }

        switch leg {
        case .reset, .parking:
            // No initial wait. A fresh fish should come alive immediately; a recovering fish starts
            // from the point actually on screen, not wherever its old oscillator would now be.
            let sign = abs(visible) < 0.002 ? (random.unit() < 0.5 ? -1.0 : 1.0) : (visible > 0 ? -1.0 : 1.0)
            begin(from: visible, direction: sign, at: time, first: true)
            return visible
        case .waiting(let at, let until):
            if time >= until {
                begin(from: at, direction: at > 0 ? -1 : 1, at: time, first: false)
            }
            return at
        case .crossing(let from, let to, let since, let duration):
            let p = (time - since) / duration
            if p >= 1 {
                // Some turns linger and some almost pass through; this is not a metronomic sine loop.
                let linger = random.unit() < 0.27 ? random.pick(0.48...0.95) : random.pick(0.04...0.34)
                leg = .waiting(at: to, until: time + linger)
                return to
            }
            return from + (to - from) * Self.smooth(p)
        }
    }

    private mutating func begin(from: Double, direction: Double, at time: Double, first: Bool) {
        let distance = random.pick(0.019...Self.maximumOffset)
        let duration = first ? random.pick(1.35...1.95) : random.pick(2.15...3.25)
        leg = .crossing(from: from, to: direction * distance, since: time, duration: duration)
    }

    private static func smooth(_ raw: Double) -> Double {
        let t = min(max(0, raw), 1)
        return t * t * (3 - 2 * t)
    }
}
