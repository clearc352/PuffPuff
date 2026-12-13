import Foundation

/// Model-side names match the eye patches: positive model Z is on the viewer's left at rest.
public enum PectoralSide: Equatable, Sendable { case left, right }

public enum FinHighFiveSurface {
    /// Classify ONLY the rest-space point of the frontmost visible body triangle
    /// after picking the *displayed* mesh. Never pass window- or silhouette-padded hits.
    public static func side(at p: SIMD3<Float>, camera: SIMD3<Float>) -> PectoralSide? {
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite,
              camera.x.isFinite, camera.y.isFinite, camera.z.isFinite,
              p.x >= 0.008, p.x <= 0.117, p.y >= -0.230, p.y <= 0.006 else { return nil }
        let side: PectoralSide = p.z >= 0 ? .left : .right
        // The authored trunk and fins are one continuous mesh. Its lateral flank is
        // asymmetric and slopes inward below the fin: a constant |Z| cutoff either
        // grabs plain flank or discards the actually visible lower insertion.
        let lowerRoot = max(0, min(1, (-p.y - 0.105) / 0.10))
        let root: Float = (side == .left ? 0.3995 : 0.393) - 0.032 * lowerRoot * lowerRoot
        guard abs(p.z) >= root, abs(p.z) <= 0.502 else { return nil }
        // In a head-on view either visible silhouette fin is OK. At oblique angles
        // deliberately decline the far side even if a tiny rim peeks out. A rear
        // head-on view has no near side and should not pick either wing.
        let frontalTolerance = 0.065 * max(0, camera.x)
        guard (side == .left ? camera.z : -camera.z) >= -frontalTolerance,
              camera.x > 0 || abs(camera.z) > 0.14 * abs(camera.x) else { return nil }
        return side
    }
}

public struct FinHighFiveFrame: Equatable, Sendable {
    /// Additive, normalized deflection for each pectoral fin (not the tail).
    public var leftFin: Double = 0
    public var rightFin: Double = 0
    /// Screen convention at rest: positive is right.
    public var gaze: Double = 0
    /// Add to local body roll, in radians. No translational/window component.
    public var roll: Double = 0
    public static let neutral = Self()

    fileprivate init() {}
    fileprivate init(_ side: PectoralSide, lead: Double, follow: Double, look: Double, tilt: Double) {
        let s: Double = side == .right ? 1 : -1
        leftFin = side == .left ? lead : follow
        rightFin = side == .right ? lead : follow
        gaze = s * look
        roll = -s * tilt
    }
}

/// Pointer-click ownership; independent of biological touch identity/haptics and forehead scoring.
/// Feed *screen* points for distance, the frontmost visible fin (nil if unknown/covered) for identity.
/// Invalidate also on focus loss, listener shutdown, window/reparent/geometry changes, etc.
public struct FinHighFive: Sendable {
    private struct Press: Sendable { let side: PectoralSide; let point: CGPoint; let at: Double; var last: Double }
    private struct Release: Sendable { let side: PectoralSide; let at: Double; let preparation: Double }
    private var press: Press?
    private var release: Release?
    public var activeSide: PectoralSide? { press?.side }
    public static let releaseDuration: Double = 0.72
    public init() {}

    @discardableResult public mutating func begin(_ side: PectoralSide, at point: CGPoint, time: Double) -> Bool {
        guard press == nil, time.isFinite, point.x.isFinite, point.y.isFinite else { return false }
        release = nil
        press = Press(side: side, point: point, at: time, last: time)
        return true
    }
    public mutating func track(_ side: PectoralSide?, at point: CGPoint, time: Double) {
        guard var p = press else { return }
        guard side == p.side, time.isFinite, time >= p.last,
              point.x.isFinite, point.y.isFinite,
              hypot(point.x - p.point.x, point.y - p.point.y) < 5 else { cancel(); return }
        p.last = time
        press = p
    }
    @discardableResult public mutating func end(_ side: PectoralSide?, at point: CGPoint, time: Double) -> Bool {
        track(side, at: point, time: time)
        guard let p = press else { return false }
        press = nil
        release = Release(side: p.side, at: time, preparation: Self.ease(time-p.at, 0, 0.13))
        return true
    }
    public mutating func cancel() { press = nil; release = nil }

    /// Pure sampling. A held fin cocks *down* a little and the gaze leads the clap.
    /// Upon release the touched fin opens first, the smaller reply on the other
    /// side lags about a fifth of a second; no timers, delayed haptics or game score.
    public func frame(at time: Double) -> FinHighFiveFrame {
        guard time.isFinite else { return .neutral }
        if let p = press {
            let t = time - p.at
            guard t >= 0 else { return .neutral }
            let w = Self.ease(t, 0, 0.13)
            return .init(p.side, lead: -0.17*w, follow: 0, look: 0.33*w, tilt: -0.020*w)
        }
        guard let r = release else { return .neutral }
        let t = time - r.at
        guard t >= 0, t < Self.releaseDuration else { return .neutral }
        let prep = r.preparation * (1 - Self.ease(t, 0, 0.135))
        let lead = Self.beat(t, 0, 0.15, 0.38)
        let follow = Self.beat(t, 0.17, 0.34, 0.62)
        let tuck = Self.beat(t, 0.35, 0.47, 0.66)
        let look = Self.beat(t, 0, 0.135, 0.72)
        let tilt = Self.beat(t, 0.015, 0.20, 0.62)
        return .init(r.side, lead: -0.17*prep + 0.90*lead - 0.09*tuck,
                     follow: 0.35*follow, look: 0.33*prep + 0.50*look,
                     tilt: -0.020*prep + 0.054*tilt)
    }

    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let v = min(1, max(0, (t-a)/(b-a)))
        return v*v*(3-2*v)
    }
    private static func beat(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        ease(t, a, b) * (1 - ease(t, b, c))
    }
}
