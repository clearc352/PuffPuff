import Foundation
import simd

/// Rigid motion and subtle changes in the drawn silhouette for one satisfied breath.
public struct ExhaleBodyFrame: Equatable, Sendable {
    public internal(set) var axes: SIMD3<Float>
    /// Pitch around horizontal camera-space x, in radians; negative lifts the snout.
    public internal(set) var pitch: Float
    /// Scene-space y only. The transparent desktop window does not move.
    public internal(set) var height: Float
    public let finWeight: Double
    public let finTarget: Double
    // Visual rail reach only. Both renderers and the mesh picker use the same root;
    // an overlapping celebration inherits this translation but not idle squash or pitch.
    public internal(set) var lateral: Float = 0
    public internal(set) var railLift: Float = 0
    /// Spin about the authored left/right axis, after the asset's resting yaw (not camera X).
    public internal(set) var somersault: Float = 0
    var railRetention: Float = 1
    package var inheritIdleShape: Float = 0
    public func localTurn(restingYaw: Float) -> simd_quatf {
        let yaw = simd_quatf(angle: restingYaw, axis: [0, 1, 0])
        return simd_quatf(angle: somersault, axis: yaw.act([1, 0, 0]))
    }
    public static let neutral = Self(axes: .one, pitch: 0, height: 0, finWeight: 0, finTarget: 0)
    public func pose(base p: PetPose) -> PetPose {
        guard finWeight > 0 else { return p }
        return PetPose(lean:p.lean, gaze:p.gaze, finDeflection:p.finDeflection+(finTarget-p.finDeflection)*finWeight,
                       eyelidClosure:p.eyelidClosure, bellyCompression:p.bellyCompression,
                       attention:p.attention, breathing:p.breathing, cheekPuff:p.cheekPuff)
    }
}

public enum HeadEggExhaleBody {
    private static func ramp(_ t: Double, _ start: Double, _ end: Double) -> Double {
        let u = min(1, max(0, (t-start)/(end-start)))
        return u*u*(3-2*u)
    }
    public static func frame(at t: Double) -> ExhaleBodyFrame {
        guard t.isFinite, t > 0.88, t < HeadRhythmTimeline.visualDuration else {return .neutral}
        let end=HeadRhythmTimeline.visualDuration
        let full=ramp(t,0.88,1.30)*(1-ramp(t,2.06,2.69))
        let lift=ramp(t,0.94,1.43)*(1-ramp(t,1.93,2.51))
        let release=ramp(t,1.93,2.47)*(1-ramp(t,2.47,end))
        let finIn=ramp(t,0.91,1.37),finOut=ramp(t,1.45,2.37)
        let visibility=ramp(t,0.88,1.22)*(1-ramp(t,2.41,end))
        let dorsal=Float(full)
        return .init(axes:[1-0.015*dorsal,1+0.040*dorsal,1+0.055*dorsal],
                     pitch:Float(-0.130*lift+0.027*release),
                     height:Float(0.008*lift-0.009*release),
                     finWeight:visibility,finTarget:0.57*finIn-0.78*finOut)
    }
}
