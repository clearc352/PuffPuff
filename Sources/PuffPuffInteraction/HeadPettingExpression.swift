import Foundation

/// Visual performance only. No timer, actuator, contact identities, geometry or desktop travel.
/// The caller supplies qualified progress, the fading motion envelope and the elapsed time
/// since the same ordinary expressive accent that feeds the haptic scheduler.
public enum HeadPettingExpression {
    private static func smooth(_ x: Double) -> Double {
        let u = max(0, min(1, x))
        return u * u * (3 - 2 * u)
    }

    /// A single directional stroke can be noticed before any score is earned. This layer
    /// has no counter, never reads pressure and decays even when the finger parks.
    static func noticing(base p: PetPose, age: Double, toward: Double, seconds: Double) -> PetPose {
        guard age.isFinite, age >= 0, age < 0.81, toward.isFinite else { return p }
        let strength = smooth(age / 0.105) * (1 - smooth((age-0.20)/0.61))
            * (1-smooth(seconds/1.25))
        let side = max(-1,min(1,toward))
        return .init(lean:p.lean+(0.22*side-p.lean)*strength,
            gaze:p.gaze+(0.69*side-p.gaze)*strength,
            finDeflection:p.finDeflection+(0.67-p.finDeflection)*strength,
            eyelidClosure:p.eyelidClosure*(1-0.72*strength), bellyCompression:p.bellyCompression,
            attention:p.attention+(0.68-p.attention)*strength, breathing:p.breathing,
            cheekPuff:p.cheekPuff)
    }

    public static func pose(seconds: Double, stage: HeadPettingStage, toward: Double,
                            warmth: Double, time: Double, accentAge: Double = .infinity) -> PetPose {
        guard seconds.isFinite, warmth.isFinite, time.isFinite, warmth > 0 else { return .rest }
        let w = min(1, warmth)
        let side = toward.isFinite ? max(-1, min(1, toward)) : 0
        // Use the same earned-motion scale as the domain, with no stage-sized discontinuity.
        let peak = HeadPettingSession.eggQualifyingSeconds
        let s = max(0, min(peak, seconds))
        let curious = smooth(s / 2.35)
        let comfort = smooth((s - 1.1) / (peak - 1.1))
        // Slow movement between strokes, not a fin tremor that speeds up with the trackpad.
        // The distinct faster accents are instead tied to the incoming opportunities below.
        let tide = sin((time.truncatingRemainder(dividingBy: 2.1) / 2.1) * 2 * .pi)
        var accent = 0.0
        var returnSweep = 0.0
        if accentAge.isFinite && accentAge >= 0 && accentAge < 0.34 {
            // The fin engages on the first drawn frame; the release takes three times longer.
            if accentAge < 0.064 {
                let r = 1 - accentAge / 0.064
                accent = 1 - r*r
            } else { accent = 1 - smooth((accentAge - 0.064) / 0.276) }
        }
        if accentAge.isFinite && accentAge > 0.16 && accentAge < 0.41 {
            // Relaxed counter-stroke after the fin opens, not a second cue or tap.
            let u = (accentAge - 0.16) / 0.25
            returnSweep = pow(sin(.pi * u), 2)
        }
        let lean = side * (0.045 + 0.43*curious + 0.24*comfort + 0.17*comfort*accent)
                   + (0.075*curious + 0.16*comfort)*tide
        let fin = (0.045*curious + 0.31*comfort)*tide - 0.06*comfort
                  + (0.046 + 0.19*curious + 0.49*comfort)*accent - 0.28*comfort*returnSweep
        // First returns widen the silhouette and turn the face into the hand. As the
        // eyes soften the initial fin salute is released: a phrase, not faster flapping.
        // At the approved pleased threshold the additive phrase has faded completely.
        let early = smooth(s/0.58) * (1-smooth((s-1.78)/1.22))
        let soften = smooth((s-0.36)/1.48)
        return PetPose(
            lean: w * max(-0.96, min(0.96, lean + early * side * (0.17 + 0.08*soften))),
            gaze: w * side * (0.065 + 0.62*curious + 0.16*comfort + early*(0.23 - 0.12*soften)),
            finDeflection: w * max(-0.85, min(1, fin + early*(0.58-0.35*soften))),
            eyelidClosure: w * (0.018 + 0.125*curious + 0.54*comfort + 0.09*comfort*accent + early*0.13*soften),
            attention: w * (0.035 + 0.30*curious + 0.16*comfort + early*(0.32-0.18*soften)),
            cheekPuff: w * early*soften*0.25)
    }
}
