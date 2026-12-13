import Foundation
import simd

/// Chosen once by the scoring owner. Sampling either timeline is pure, including debug previews.
public enum HeadEggVariant: String, Equatable, Sendable {
    case exhale, backflip

    static func choice(ticket: UInt64) -> Self {
        // Exactly two equal ranges of the 64-bit sample; there is no modulo bias.
        ticket < (UInt64(1) << 63) ? .exhale : .backflip
    }
    public static func draw() -> Self {
        var rng = SystemRandomNumberGenerator()
        return choice(ticket: rng.next())
    }

    public var visualDuration: Double {
        switch self { case .exhale: HeadRhythmTimeline.visualDuration; case .backflip: HeadRhythmTimeline.duration }
    }

    public func scale(at elapsed: Double) -> Double {
        self == .exhale ? HeadRhythmTimeline.inflationScale(at: elapsed) : 1
    }

    public func body(at elapsed: Double) -> ExhaleBodyFrame {
        self == .exhale ? HeadEggExhaleBody.frame(at: elapsed) : Backflip.body(elapsed)
    }

    public func face(base: PetPose, elapsed: Double) -> PetPose {
        // Flip fins and eyes must survive a release without borrowing the exhale epilogue.
        if self == .exhale { return HeadEggExhaleFace.pose(base: base, elapsed: elapsed) }
        return Backflip.face(base, elapsed)
    }

    public func previewPose(at elapsed: Double, toward: Double) -> PetPose {
        self == .exhale ? HeadRhythmTimeline.pose(at: elapsed, toward: toward) : .rest
    }

    func presented(at elapsed: Double, toward: Double, from entry: PetPose, settlingTo natural: PetPose) -> PetPose {
        if self == .exhale {
            return HeadRhythmTimeline.presented(at: elapsed, toward: toward, from: entry, settlingTo: natural)
        }
        // The independent body / face film is the only performance. Silence the ordinary
        // expression while it plays, including on the last physical sample before lift.
        return entry.interpolated(to: .rest, fraction: Backflip.ease(elapsed, 0, 0.17))
            .interpolated(to: natural, fraction: Backflip.ease(elapsed, 1.04, visualDuration))
    }
}

private enum Backflip {
    static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t-a)/(b-a)))
        return x*x*(3-2*x)
    }
    static func body(_ t: Double) -> ExhaleBodyFrame {
        guard t.isFinite, t >= 0, t < HeadRhythmTimeline.duration else { return .neutral }
        // A small forward nod into the first tap, open the fins on the second, inverted at
        // the third. Nose rises BEFORE the belly rolls over. Settle with one damped correction.
        let tuck = ease(t,0,0.105)*(1-ease(t,0.105,0.17))
        let phase = ease(t,0.17,0.85)
        let crest = sin(.pi*phase)
        let catchDown = ease(t,0.78,0.94)*(1-ease(t,0.94,1.13))
        let rebound = ease(t,0.97,1.11)*(1-ease(t,1.11,1.34))
        let fin = ease(t,0.012,0.17)*(1-ease(t,0.17,0.35))
        let folded = ease(t,0.22,0.42)*(1-ease(t,0.57,0.78))
        let landingFin = ease(t,0.60,0.84)*(1-ease(t,0.93,1.26))
        let squash = Float(0.035*tuck+0.038*catchDown)
        var f = ExhaleBodyFrame(axes:[1+squash*0.6,1-squash,1+squash*0.3],
            pitch:0,height:Float(-0.004*tuck+0.022*crest-0.005*catchDown+0.002*rebound),
            finWeight:ease(t,0,0.13)*(1-ease(t,1.08,1.34)),
            finTarget:0.86*fin-0.62*folded+0.66*landingFin)
        f.somersault = Float(0.145*tuck - 2 * .pi * phase - 0.087*catchDown + 0.035*rebound)
        f.railRetention = Float(1 - ease(t,0,0.22)*(1-ease(t,0.97,1.34)))
        f.inheritIdleShape = Float(1 - ease(t,0,0.17)*(1-ease(t,1.04,1.34)))
        return f
    }
    static func face(_ p: PetPose, _ t: Double) -> PetPose {
        guard t.isFinite, t > 0, t < HeadRhythmTimeline.duration else { return p }
        let squint=ease(t,0.06,0.31)*(1-ease(t,0.57,0.80))
        let smile=ease(t,0.69,0.91)*(1-ease(t,1.03,1.34))
        let weight=max(squint,smile)
        guard weight > 0 else { return p }
        return .init(lean:p.lean,gaze:p.gaze,finDeflection:p.finDeflection,
                     eyelidClosure:p.eyelidClosure+(1-p.eyelidClosure)*(0.36*squint+0.51*smile),
                     bellyCompression:p.bellyCompression,attention:p.attention,breathing:p.breathing,
                     cheekPuff:p.cheekPuff+(1-p.cheekPuff)*0.3*smile)
    }
}
