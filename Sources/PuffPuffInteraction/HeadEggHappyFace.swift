import Foundation

/// A purely visual, memoryless overlay for the earned egg and its silent preview.
/// The base is the pose for THIS frame. Neither contacts nor haptic requests enter this function.
public enum HeadEggHappyFace {
    private static func ease(_ x: Double) -> Double {
        let u = max(0, min(1, x))
        return u * u * (3 - 2 * u)
    }

    /// Pick up the old settling blink rather than opening the eyes and blinking again.
    public static func weight(elapsed t: Double) -> Double {
        guard t.isFinite, t > 0.92, t < HeadRhythmTimeline.visualDuration else { return 0 }
        let arrival = ease((t - 0.92) / 0.30)
        let release = 1 - ease((t - 2.12) / (HeadRhythmTimeline.visualDuration - 2.12))
        return arrival * release
    }

    public static func pose(base: PetPose, elapsed t: Double) -> PetPose {
        let w = weight(elapsed: t)
        guard w > 0 else { return base }
        let phase = (t - 1.22) / 0.90
        let finPerk = phase > 0 && phase < 1 ? pow(sin(.pi * phase), 2) : 0.0
        let eyePhase = (t - 1.52) / 0.54
        let crinkle = eyePhase > 0 && eyePhase < 1 ? pow(sin(.pi * eyePhase), 2) : 0.0
        // A half-lidded, open smile, briefly squeezing with the raised cheeks. Fin warmth
        // is one slow arc across the hold, not a fourth beat. Preserve the real settling
        // blink when it closes farther than this expression.
        let relaxedLids = 0.61 + 0.16 * crinkle
        let look = base.gaze * 0.80
        let target = PetPose(
            lean: max(-1, min(1, base.lean * 0.84 + 0.08 + 0.075 * finPerk)),
            gaze: look,
            finDeflection: max(-1, min(1, base.finDeflection * 0.28 + 0.19 + 0.23 * finPerk)),
            eyelidClosure: max(relaxedLids, min(1, base.eyelidClosure)),
            bellyCompression: base.bellyCompression,
            attention: max(base.attention, 0.28), breathing: base.breathing,
            cheekPuff: max(base.cheekPuff, 0.76 + 0.12 * crinkle))
        return base.interpolated(to: target, fraction: w)
    }
}
