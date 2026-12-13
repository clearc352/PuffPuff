import Foundation

/// A silent, additive art direction for a single earned breath. This clock is shared by
/// the actual finale and its preview; nothing here tracks touch or owns the body.
public enum HeadEggExhaleFace {
    private static func ease(_ x: Double) -> Double {
        let q = min(1,max(0,x))
        return q*q*(3-2*q)
    }

    public static func weight(elapsed t: Double) -> Double {
        guard t.isFinite, t > 0.90, t < HeadRhythmTimeline.visualDuration else { return 0 }
        return ease((t-0.90)/0.32) * (1-ease((t-2.37)/(HeadRhythmTimeline.visualDuration-2.37)))
    }

    /// Single smooth outward breath, just before and during the downward settling motion.
    /// This is not a rhythm score and is never emitted as a haptic event.
    public static func breath(elapsed t: Double) -> Double {
        guard t.isFinite, t > 1.95, t < 2.62 else { return 0 }
        return ease((t-1.95)/0.30) * (1-ease((t-2.25)/0.37))
    }

    public static func pose(base: PetPose, elapsed t: Double) -> PetPose {
        let w = weight(elapsed:t)
        guard w > 0 else { return base }
        let air = breath(elapsed:t)
        // The resting asset already smiles. Do not add an excited second squeeze. Preserve
        // a deeper genuine settling blink and let the eyelids open a little as air escapes.
        let lids = max(base.eyelidClosure, 0.59 + 0.055*ease((t-1.18)/0.50) - 0.12*air)
        let full = 0.52 + 0.13*ease((t-1.15)/0.45)
        let cheeks = max(base.cheekPuff, full * (1 - 0.89*ease((t-1.97)/0.55)))
        return PetPose(lean:base.lean, gaze:base.gaze*(1-0.21*w),
                       finDeflection:base.finDeflection,
                       eyelidClosure:base.eyelidClosure + (lids-base.eyelidClosure)*w,
                       bellyCompression:base.bellyCompression, attention:base.attention,
                       breathing:base.breathing, cheekPuff:base.cheekPuff+(cheeks-base.cheekPuff)*w)
    }
}
