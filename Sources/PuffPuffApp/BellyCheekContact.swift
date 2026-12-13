import Foundation
import simd
import PuffPuffInteraction

/// For raw stroking only. Material-bound native clicks and drags stay unchanged.
enum BellyCheekPatch {
    static func horizontal(_ hit: PetSurfaceHit, _ surface: SIMD3<Float>?) -> Double? {
        if let x=hit.belly {return x}
        guard hit == .other,let p=surface,p.x.isFinite,p.y.isFinite,p.z.isFinite else{return nil}
        let z=abs(p.z-0.004)
        // Mesh-space lower cheek on the forward flanks, below the painted eyes, beside
        // the lips, and forward of either pectoral insertion. Continue down to the belly seam.
        guard p.x>0.125,p.y < -0.046,p.y > -0.31,z>0.080,z<0.393,
              (z>0.122 || p.y < -0.117),!NoseTeasePatch.contains(p) else{return nil}
        return Double(min(1,max(-1,-p.z/0.40)))
    }
    static func nearEdge(_ hit:PetSurfaceHit,_ surface:SIMD3<Float>?)->Bool {
        guard hit == .other,let p=surface,p.x.isFinite,p.y.isFinite,p.z.isFinite else{return false}
        return p.x>0.12 && p.y < -0.040 && p.y > -0.36 && abs(p.z)<0.415 &&
             (abs(p.z)>0.077 || p.y < -0.12) && !NoseTeasePatch.contains(p)
    }
}
/// No scoring or timers here. Render probes can *pause* or reject, never renew the lease.
struct BellyEdgeContact {
    static let maximumGap=0.18
    private var finger:Int?,anchor=CGPoint.zero,verified = -Double.infinity
    private(set) var paused=false
    mutating func reset(){self=Self()}
    func recent(_ t:Double)->Bool { t.isFinite && (0...Self.maximumGap).contains(t-verified) }
    mutating func verified(_ id:Int,point:CGPoint,at t:Double) {
        finger=id;anchor=point;verified=t;paused=false
    }
    mutating func mayPause(_ id:Int?,at point:CGPoint,time:Double,scale:PetDisplayScale,near:Bool)->Bool {
        guard let id, id==finger,near,recent(time),
              hypot(point.x-anchor.x,point.y-anchor.y)<=max(4,13*Double(scale.rawValue)/100) else{return false}
        paused=true;return true
    }
}
