import Foundation
import simd

/// Authored rest-surface coordinates, +X forward. The caller additionally requires the
/// *nearest visible* Body triangle and no higher-priority part. This patch is never a handle.
public enum NoseTeasePatch {
    public static let anchor = SIMD3<Float>(0.448, -0.059, 0.004)
    public static func contains(_ p: SIMD3<Float>) -> Bool {
        // The real lip spans x .412... .461, y -.099... -.020, z -.048... .057.
        // Leave a small rim under the nose without bleeding upward into the grip bridge.
        guard p.x > 0.365, p.y < 0.025 else { return false }
        let lip = SIMD2<Float>((p.y - anchor.y) / 0.078, (p.z - anchor.z) / 0.086)
        return simd_length_squared(lip) <= 1
    }
}

/// A bounded, purely visual reaction. Offsets are fractions of visible fish width in
/// screen axes (+Y up); apply to the rendered fish, never the desktop window.
public struct NoseTeaseFrame: Equatable, Sendable {
    public let lateral, lift, tilt, finFold, pout: Double
    public let opening, cheek, lid, tail, stretch, pitch: Double
    public let look: SIMD2<Float>
    public let didTrigger, active: Bool
    public static let neutral = Self(lateral: 0, lift: 0, tilt: 0, finFold: 0, pout: 0,
                                     opening: 0, cheek: 0, lid: 0, tail: 0, stretch: 0, pitch: 0,
                                     look: .zero, didTrigger: false, active: false)

    /// These channels are already drawn by both renderers and are shared with the picker.
    /// Do not create an emitter, gesture owner, separate morph cache or desktop translation.
    public func face(over p: PetPose) -> PetPose {
        guard active else { return p }
        return PetPose(lean:p.lean,gaze:p.gaze,finDeflection:min(1,max(-1,p.finDeflection + tail)),
                       eyelidClosure:p.eyelidClosure+(1-p.eyelidClosure)*lid,
                       bellyCompression:p.bellyCompression,attention:p.attention,
                       breathing:p.breathing,cheekPuff:max(p.cheekPuff,cheek))
    }
    public func body(over base: ExhaleBodyFrame) -> ExhaleBodyFrame {
        guard active else { return base }
        var f=base
        let s=Float(stretch)
        // Squash before the jump, streamline in flight, then round back out on braking.
        f.axes *= SIMD3(1+0.7*s,1-0.83*s,1+0.35*s)
        f.pitch += Float(pitch)
        return f
    }
}

public struct NoseTeaseSession: Sendable {
    private typealias Point = SIMD2<Double>
    private struct Sample: Sendable {
        let t: Double
        let p, nose: Point
        let w: Double
        var r: Double { simd_distance(p, nose) / w }
    }
    private enum Phase: Sendable {
        case idle
        case approach(Sample)
        case dwell(Sample)
        case ready(Sample)
        case away(touch: Sample, retreat: Sample, direction: Point)
        case play(start: Double, direction: Point)
    }
    private var phase: Phase = .idle
    private var lastTick: Double?
    private var scale: Double?
    private var nextAllowed = -Double.infinity

    /// Freeze the displayed swimming pose only after an independently verified inbound
    /// cursor move. The user need not chase the nose through a 250 ms deliberate pause.
    public var awaitingReturn: Bool {
        switch phase {case .dwell,.ready,.away,.play:return true;default:return false}
    }
    /// An idle nose gesture cannot even seed its approach from directly on the tip,
    /// nor outside its capture radius. No WindowServer proof is necessary for a no-op.
    /// A seeded candidate, dwell, retreat and playback still require full visibility.
    public func requiresProof(distance: Double, modelWidth: Double) -> Bool {
        if case .idle = phase {
            return distance >= 0.090 * modelWidth && distance <= 0.44 * modelWidth
        }
        return true
    }
    public init() {}

    /// Does not own a timer, event tap, raw listener, haptics, or mood state. Pass global
    /// pointer AND global projected nose points every existing frame, even when unavailable.
    /// `onSnout` is certified visible nearest-triangle ownership (never a screen rectangle).
    public mutating func step(at t: Double, pointer: SIMD2<Double>, snout: SIMD2<Double>,
                              modelWidth w: Double, onSnout: Bool, available: Bool) -> NoseTeaseFrame {
        guard t.isFinite else { phase = .idle; lastTick = nil; return .neutral }
        let jump = lastTick.map { t < $0 || t - $0 > 0.36 } ?? false
        let resized = scale.map { abs(w - $0) > max(w, $0) * 0.12 } ?? false
        lastTick = t; scale = w
        guard available, w.isFinite, w > 1, pointer.x.isFinite, pointer.y.isFinite,
              snout.x.isFinite, snout.y.isFinite, !jump, !resized else {
            phase = .idle; return .neutral
        }
        if case let .play(start, direction) = phase {
            if t - start < Self.duration { return Self.pose(age: t - start, direction: direction, fired: false) }
            phase = .idle
        }
        guard t >= nextAllowed else { phase = .idle; return .neutral }
        let s = Sample(t: t, p: pointer, nose: snout, w: w)
        // Never keep a latent candidate across a trip to another part of the desktop.
        guard s.r <= 0.44 else { phase = .idle; return .neutral }
        switch phase {
        case .idle:
            seed(s, onSnout: onSnout)
        case .approach(let from):
            if t - from.t > 1.25 {
                seed(s, onSnout: onSnout)
            } else if onSnout {
                // Need both actual cursor travel toward the original nose and convergence
                // on the live nose. Translating the desktop window under a resting cursor fails.
                let inward = Self.unit(from.nose - from.p)
                if simd_dot(s.p - from.p, inward) / w >= 0.047,
                   from.r - s.r >= 0.040 {
                    phase = .dwell(s)
                } else { phase = .idle }
            } else if s.r > from.r + 0.01 || simd_distance(s.p, from.p) / w < 0.004 {
                // A stationary pointer may wait outside indefinitely; it still must move inward.
                phase = .approach(s)
            }
        case .dwell(let touch):
            if !onSnout || simd_distance(s.p, touch.p) / w > 0.038 {
                seed(s, onSnout: onSnout)
            } else if t - touch.t + 0.00001 >= 0.25 {
                phase = .ready(s)
            }
        case .ready(let touch):
            if t - touch.t > 1.6 {
                seed(s, onSnout: onSnout)
            } else if !onSnout {
                let displacement = s.p - touch.p
                let outward = Self.unit(s.p - s.nose)
                if s.r - touch.r >= 0.052,
                   simd_dot(displacement, outward) / w >= 0.060 {
                    phase = .away(touch: touch, retreat: s, direction: Self.unit(displacement))
                }
            }
        case .away(let touch, let retreat, let direction):
            if t - touch.t > 2.30 || t - retreat.t > 1.08 {
                seed(s, onSnout: onSnout)
            } else if onSnout {
                // Return must reverse the actual retreat; grazing the tip of a moving
                // fish or reentering from an unrelated side cannot finish the gesture.
                let reverse = simd_dot(retreat.p - s.p, direction) / w
                if reverse >= 0.046, retreat.r - s.r >= 0.038 {
                    nextAllowed = t + 7.5
                    phase = .play(start: t, direction: direction)
                    return Self.pose(age: 0, direction: direction, fired: true)
                }
                phase = .idle
            } else if simd_dot(s.p - retreat.p, direction) / w > 0.006,
                      s.r > retreat.r {
                phase = .away(touch: touch, retreat: s, direction: direction)
            }
        case .play: break // sampled above
        }
        return .neutral
    }

    private mutating func seed(_ s: Sample, onSnout: Bool) {
        phase = (!onSnout && s.r >= 0.090 && s.r <= 0.44) ? .approach(s) : .idle
    }
    private static func unit(_ v: Point) -> Point {
        let length = simd_length(v)
        return length > 1e-9 ? v / length : .zero
    }
    private static func ease(_ x: Double) -> Double {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }
    private static func arch(_ t: Double, _ onset: Double, _ crest: Double, _ end: Double) -> Double {
        guard t >= onset && t < end else { return 0 }
        return t <= crest ? ease((t - onset) / (crest - onset)) : 1 - ease((t - crest) / (end - crest))
    }
    // The three distinct silhouettes read at the smallest size without particles or HUD:
    // coil back -> shoot past an empty target -> throw the fins out as water brakes.
    // Eyes lead the body; after the miss they search the empty spot then blink on the return.
    public static let duration = 1.56
    private static func pose(age t: Double, direction d: Point, fired: Bool) -> NoseTeaseFrame {
        let coil=arch(t,0,0.17,0.36), focus=arch(t,0,0.14,0.56)
        let reach=arch(t,0.16,0.42,0.87), snap=arch(t,0.16,0.34,0.56)
        let brake=arch(t,0.39,0.63,0.92), drift=arch(t,0.63,0.87,1.19)
        let peek=arch(t,0.79,1.08,1.48), blink=arch(t,1.11,1.19,1.30)
        let settle=arch(t,1.05,1.26,duration)
        let travel=0.164*reach - 0.046*coil - 0.024*drift + 0.008*settle
        let x=d.x, y=d.y
        let look=SIMD2<Float>(Float(x*(0.76*focus+0.74*brake-0.48*peek)),
                              Float(y*(0.63*focus+0.64*brake)-0.28*drift+0.22*peek))
        return .init(lateral:x*travel,
                     lift:0.79*y*travel + 0.050*reach - 0.020*coil - 0.025*drift + 0.008*settle,
                     tilt:x*(0.10*coil-0.22*reach+0.19*brake+0.085*peek-0.045*settle),
                     finFold:0.77*coil-0.25*snap-0.88*brake+0.24*drift-0.13*settle,
                     pout:0.83*arch(t,0.19,0.33,0.50)+0.56*peek,
                     opening:0.95*arch(t,0.23,0.415,0.57)+0.32*arch(t,0.62,0.78,1.06),
                     cheek:0.48*coil+0.43*peek,lid:0.38*coil+0.32*drift+0.88*blink,
                     tail:x*(0.62*snap-0.72*brake+0.38*drift-0.14*settle),
                     stretch:0.11*snap-0.11*coil-0.073*brake+0.025*settle,
                     pitch:0.13*coil-0.19*reach+0.19*brake-0.055*peek,
                     look:look,didTrigger:fired,active:true)
    }
}
