import Foundation
import simd
import PuffPuffInteraction

extension PetSurfaceHit {
    // Gesture-only. These are nearest visible anatomical triangles; neither
    // this nor the pending approach opens a native click aperture.
    var rubSurface: Self {
        switch self {
        // The thin upper-bridge overlap is part of the same extended brow.
        // Preserve the native handle; only a raw stroke sees this as skin.
        case .continuationBrow(let x), .bridge(let x,.near), .bridge(let x,.far),
             .extendedBrow(let x), .upperForehead(let x): .pettingRim(x)
        default: self
        }
    }
}

/// Optional same-finger slide-in. Off-pet time and motion are never forwarded
/// to the scorer. Require a small real backtrack (not just crossing the pet),
/// movement on the physical pad AND global pointer, all while actually on the head.
struct ForeheadApproach {
    private var id:Int?
    private var lastT = -Double.infinity
    private var fenced=false
    private var start:CGPoint?, last=CGPoint.zero, since=0.0, path=0.0, padPath=0.0
    private var pad=SIMD2<Double>.zero
    mutating func reset(){self=Self()}
    mutating func forbid(){fenced=true;start=nil}
    mutating func step(_ c:TouchContact,screen:CGPoint,at t:Double,head:Bool)->Bool {
        guard !fenced else{return false}
        if let id, id != c.identity || t<=lastT || t-lastT>0.20 {forbid();return false}
        id=c.identity; lastT=t
        let physical=SIMD2<Double>(c.x,c.y)
        guard head else {start=nil;return false}
        if start==nil || t-since>1.0 {
            start=screen; last=screen; since=t; path=0;pad=physical;padPath=0;return false
        }
        let ds=hypot(screen.x-last.x,screen.y-last.y)
        path+=ds;padPath+=simd_distance(pad,physical)
        last=screen; pad=physical
        let net=hypot(screen.x-start!.x,screen.y-start!.y)
        return t-since>=0.06 && path>=2.5 && path-net>=1.15 && padPath>=0.0018
    }
}
