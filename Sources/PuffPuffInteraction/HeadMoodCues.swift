import Foundation

/// Presentation only. Uses the scoring clock; no input ownership, haptics, new clock, geometry
/// expansion or autonomous translation. Preview timelines do not own a relaxation envelope.
public enum HeadMoodCues {
    public enum RestPhase: Equatable { case none, sleepy, resting, waking }
    private static func smooth(_ x: Double) -> Double {
        let u = min(1, max(0,x)); return u*u*(3-2*u)
    }
    public static func restPhase(remaining: Double, variant: HeadEggVariant) -> RestPhase {
        let since = HeadPettingSession.eggCooldownSeconds - remaining - variant.visualDuration
        guard remaining.isFinite, remaining > 0, since >= 0 else { return .none }
        if since < 8 { return .sleepy }
        return remaining > 7 ? .resting : .waking
    }

    /// The live pose already turns the eyes and body toward the hand. Reward the first
    /// returns with a fin salute, then lift the cheeks against the softening eyes.
    /// Read the existing motion envelope, not time with a stationary finger on the glass.
    public static func affectionate(base p: PetPose, seconds: Double) -> PetPose {
        guard seconds.isFinite, seconds > 0, p != .rest else { return p }
        let envelope = smooth(max(p.attention, p.eyelidClosure) / 0.39)
        // The fins acknowledge first. The cheeks and eyelids follow, rather than
        // all three morphs advancing in lockstep like a progress indicator.
        let welcome = smooth((seconds-0.42)/0.88)
        let soften = smooth((seconds-0.85)/1.15)
        let settle = smooth((seconds-1.85)/1.42)
        let finLift = 0.43*welcome*envelope
        let lifted = p.finDeflection+(1-p.finDeflection)*finLift
        // Keep a part of each authored fin accent while letting the resting pose
        // sink through neutral as affection grows.
        let fin = lifted+(-0.32-lifted)*0.72*settle*envelope
        let cheek = (0.09*soften+0.47*settle)*envelope
        let lids = (0.10*soften+0.17*settle)*envelope
        // Working with the relax-face morph also softens the lips; do not
        // crush the final closed phase of a genuine blink or move the forehead.
        let lidRoom = max(0,0.84-p.eyelidClosure)
        return .init(lean:p.lean, gaze:p.gaze,
            finDeflection:fin,
            eyelidClosure:p.eyelidClosure+lidRoom*lids,
            bellyCompression:p.bellyCompression, attention:p.attention, breathing:p.breathing,
            cheekPuff:p.cheekPuff+(1-p.cheekPuff)*cheek)
    }

    /// A settling breath after the last authored frame. Early long blinks, later a
    /// lighter half-lid, finally the exact unmodified live pose. Preserve gaze/lean and
    /// belly contact channels even at maximum weight; an eye click still tracks the cursor.
    public static func resting(base p: PetPose, remaining: Double, variant: HeadEggVariant) -> PetPose {
        guard restPhase(remaining:remaining, variant:variant) != .none else { return p }
        let t = max(0, HeadPettingSession.eggCooldownSeconds-remaining-variant.visualDuration)
        let weight = smooth(t/0.76)*smooth(remaining/6.0)
        guard weight > 0 else {return p}
        let early = 1-smooth((t-4.2)/8.5)
        let breath = 0.5+0.5*cos((t-1.1)*2*Double.pi/4.6)
        // Short slow closes on a long cadence. The inter-blink face stays readable.
        let cycle = (t+0.35).truncatingRemainder(dividingBy:6.2)
        let blink = smooth((cycle-1.2)/0.50)*(1-smooth((cycle-1.73)/0.70))
        let lid = (0.28+0.29*early + (0.19+0.10*early)*blink + 0.035*breath)*weight
        // Keep the resting smile inside the selectable painted-eye band; genuine live blinks may still close.
        let halfLid=min(max(0.755,p.eyelidClosure),p.eyelidClosure+(1-p.eyelidClosure)*lid)
        // A small stretch reads as waking at compact sizes. It is a single
        // smooth phrase, not a loop and not another haptic or celebration.
        let stretch = smooth((7-remaining)/2.3)*smooth((remaining-1.3)/2.0)
        let fin = -0.20-0.29*early-0.12*breath+0.52*stretch
        let sleepySmile = (0.055+0.25*early)*(1-0.78*stretch)
        return .init(lean:p.lean, gaze:p.gaze,
            finDeflection:p.finDeflection+(fin-p.finDeflection)*0.88*weight,
            eyelidClosure:halfLid,
            bellyCompression:p.bellyCompression, attention:p.attention,
            breathing:p.breathing+(0.17+0.60*breath-p.breathing)*0.82*weight,
            cheekPuff:p.cheekPuff+(1-p.cheekPuff)*sleepySmile*weight)
    }
}
