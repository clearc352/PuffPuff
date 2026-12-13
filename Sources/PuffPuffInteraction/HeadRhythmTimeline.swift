import Foundation

/// Time is elapsed seconds from the actual, qualified delight crossing, not from
/// the last animation frame. There is no position, camera transform or haptic output.
public enum HeadRhythmTimeline {
    public enum Landmark {
        public static let reachStart = 0.0
        public static let finApex = 0.170
        public static let bodyCatch = 0.510
    }
    public static let beatOffsets = [Landmark.reachStart, Landmark.finApex, Landmark.bodyCatch]
    public static let duration = 1.34
    // Purely visual epilogue. Do not lengthen the haptic lease or change its landmarks.
    public static let visualDuration = 2.82

    public static func inflationScale(at elapsed: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0.88, elapsed < visualDuration else { return 1 }
        let rise = smooth((elapsed - 0.88) / 0.34)
        let release = 1 - smooth((elapsed - 2.12) / (visualDuration - 2.12))
        return 1 + 0.18 * rise * release
    }

    private static func smooth(_ p: Double) -> Double {
        let u = min(1, max(0, p))
        return u * u * (3 - 2 * u)
    }

    /// One asymmetric gesture with a single apex. Ordinary crests have zero
    /// endpoint slopes; the very first accent deliberately begins moving on contact.
    private static func crest(_ t: Double, _ start: Double, _ peak: Double, _ end: Double,
                              prompt: Bool = false) -> Double {
        guard t >= start, t < end else { return 0 }
        if t < peak {
            let x = (t - start) / (peak - start)
            return prompt ? 1 - (1 - x) * (1 - x) : smooth(x)
        }
        return 1 - smooth((t - peak) / (end - peak))
    }

    /// Accent by itself; tested at its actual visible key moments. No belly,
    /// mouth, breathing, or desktop/window travel channels are animated here.
    public static func pose(at elapsed: Double, toward: Double) -> PetPose {
        guard elapsed.isFinite, elapsed >= 0, elapsed < duration else { return .rest }
        let h = toward.isFinite ? min(1, max(-1, toward)) : 0
        // Center strokes still have a small nose incline. Freeze this direction at entry
        // in the session, so moving across the center never switches sides mid-gesture.
        let side = (h < 0 ? -1.0 : 1.0) * (0.63 + 0.37 * abs(h))
        let nose = crest(elapsed, Landmark.reachStart, 0.078, 0.385, prompt: true)
        let fin = crest(elapsed, 0.060, Landmark.finApex, 0.315)
        let finDown = crest(elapsed, 0.315, 0.373, 0.468)
        let body = crest(elapsed, 0.303, Landmark.bodyCatch, 0.842)
        let after = crest(elapsed, 0.842, 0.920, 1.027)
        // A contented half-lid stays present through the three accents; the one deeper
        // late blink reads as settling in, not widening the eyes in alarm between taps.
        let halfLid = smooth(elapsed / 0.17) * (1 - smooth((elapsed - 1.055) / (duration - 1.055)))
        let blinkPhase = (elapsed / duration - 0.61) / 0.32
        let blink = (blinkPhase > 0 && blinkPhase < 1) ? pow(sin(.pi * blinkPhase), 2) : 0
        return PetPose(
            lean: side * (0.85 * nose - 0.83 * body + 0.12 * after),
            gaze: side * (0.42 * nose - 0.24 * body),
            finDeflection: fin - 0.40 * finDown,
            eyelidClosure: 0.49 * halfLid + 0.46 * blink,
            attention: 0.54 * nose + 0.19 * body)
    }

    /// Match the previous rendered head pose exactly on beat 1. Fade only its
    /// residue, before beat 2; a second low-pass on the designed curves would
    /// make the fin and recoil miss their haptic landmarks by several frames.
    static func presented(at elapsed: Double, toward: Double, from entry: PetPose, settlingTo natural: PetPose) -> PetPose {
        guard elapsed.isFinite else { return entry }
        if elapsed <= 0 { return entry }
        if elapsed >= duration { return natural }
        let keep = 1 - smooth((elapsed - 0.070) / 0.093)
        let p = pose(at: elapsed, toward: toward)
        func unit(_ x: Double) -> Double { min(1, max(0, x)) }
        func signed(_ x: Double) -> Double { min(1, max(-1, x)) }
        let captured = PetPose(
            lean: signed(entry.lean * keep + p.lean), gaze: signed(entry.gaze * keep + p.gaze),
            finDeflection: signed(entry.finDeflection * keep + p.finDeflection),
            eyelidClosure: unit(entry.eyelidClosure * keep + p.eyelidClosure * (1 - keep)),
            attention: unit(entry.attention * keep + p.attention))
        // Rejoin the actual current contact rather than springing to a prerecorded neutral.
        return captured.interpolated(to: natural, fraction: smooth((elapsed - 1.055) / (duration - 1.055)))
    }
}
