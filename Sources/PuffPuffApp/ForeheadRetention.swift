import Foundation
import PuffPuffInteraction
import simd

/// A strict anatomical landing owns one physical finger. Edges never arm the native
/// grip or move the strict anchor. On a tiny pet, the hand is not proportionally tinier.
struct ForeheadRetention {
    private var finger:Int?, anchor=CGPoint.zero, lastStrict = -Double.infinity
    private var lastSample = -Double.infinity, lastMotion = -Double.infinity, moveAt = -Double.infinity
    private var touchAnchor=SIMD2<Double>.zero
    private var visiblePoint=CGPoint.zero, lastVisible = -Double.infinity
    private var waitingSince:Double?
    private(set) var resumed = false
    var isSuspended:Bool { waitingSince != nil }
    private(set) var extended = false
    private(set) var edge=false
    private(set) var softEntries=0
    mutating func reset(){self=Self()}
    mutating func close(){finger=nil;edge=false;extended=false;waitingSince=nil;resumed=false;lastMotion = -.infinity}

    private func band(_ hit:PetSurfaceHit)->Double? {
        switch hit {
        case .continuationBrow(let n), .bridge(let n,.near): return n
        case .extendedBrow(let n) where extended, .bridge(let n,.far) where extended: return n
        default: return nil
        }
    }
    // All soft samples are measured from the last strict sample, not each other. A
    // second, non-renewable subsecond lease is exclusively for *non-scoring* gaps.
    private func limit(_ scale:PetDisplayScale)->CGFloat {
        let f=CGFloat(scale.rawValue)/100
        return extended ? max(18,32*f) : max(10,18*f)
    }
    // A slow human turnaround on the small pet needs a few actual pointer points.
    // Measured from the last verified surface (not from successive gap samples).
    private func outlineLeash(_ scale:PetDisplayScale)->CGFloat {
        let f=CGFloat(scale.rawValue)/100
        return extended ? max(10,17*f) : max(8,12*f)
    }
    private var gapDuration:Double { extended ? 0.46 : 0.38 }
    func resolve(_ hit:PetSurfaceHit,point:CGPoint,at now:Double,scale:PetDisplayScale)->Double?{
        guard finger != nil,(-0.003...0.16).contains(now-lastSample) else{return nil}
        if let start=waitingSince {
            guard now-start <= gapDuration, now-lastVisible <= gapDuration,
                  hypot(point.x-visiblePoint.x,point.y-visiblePoint.y)<=limit(scale) else {return nil}
        }
        if let v=hit.pettingHead{return v}
        guard let v=band(hit),
              (-0.003...(extended ? 1.45 : 0.70)).contains(now-lastStrict),
              (extended || (-0.003...0.24).contains(now-lastMotion)),
              hypot(point.x-anchor.x,point.y-anchor.y)<=limit(scale) else{return nil}
        return v
    }

    /// Briefly remember an acquired finger when a turnaround straddles the visible
    /// outline. NO score, motion, haptic, click aperture or second bout is authorized.
    /// Call only after physical identity, native ownership and button gates.
    @discardableResult
    mutating func waitOnEdge(_ hit:PetSurfaceHit,point:CGPoint,at now:Double,scale:PetDisplayScale)->Bool {
        guard finger != nil,(-0.003...0.16).contains(now-lastSample),
              (-0.003...gapDuration).contains(now-lastVisible),
              now-(waitingSince ?? now)<=gapDuration else{return false}
        switch hit {
        case .empty, .foreheadMargin:
            // A transparent or margin point is NEVER itself a hit. Permit a very shallow
            // overshoot only, measured from an actual recent, visible sample.
            guard hypot(point.x-visiblePoint.x,point.y-visiblePoint.y)<=outlineLeash(scale) else{return false}
        default:
            // On the anatomical boundary an unqualified finger may briefly slow or
            // cross into the far brow; neither condition may start a touch or score.
            switch hit {case .continuationBrow, .extendedBrow, .bridge(_,.near), .bridge(_,.far): break
            default:return false}
            guard now-lastStrict <= (extended ? 1.45 : 0.70),
                  hypot(point.x-anchor.x,point.y-anchor.y)<=limit(scale) else{return false}
        }
        if waitingSince==nil {waitingSince=now}
        return true
    }

    mutating func sample(_ c:TouchContact?,_ hit:PetSurfaceHit,point:CGPoint,at t:Double,scale:PetDisplayScale,new:Bool,eligible:Bool,provenRub:Bool=false)->Double?{
        resumed=false
        guard let c,eligible,t.isFinite else{close();return nil}
        let p=SIMD2(c.x,c.y)
        if new{
            close()
            guard let v=hit.pettingHead else{return nil}
            finger=c.identity;anchor=point;lastStrict=t;lastSample=t;touchAnchor=p;moveAt=t
            visiblePoint=point;lastVisible=t
            return v
        }
        guard finger==c.identity,t>lastSample,t-lastSample<=0.16 else{close();return nil}
        lastSample=t
        let dt=t-moveAt,dist=simd_length(p-touchAnchor)
        if dist>=0.0015 && dt>0{
            lastMotion = dt<=0.16 && (0.020...0.85).contains(dist/dt) ? t : lastMotion
            moveAt=t;touchAnchor=p
        }else if dt>=0.16{moveAt=t;touchAnchor=p}
        guard let v=resolve(hit,point:point,at:t,scale:scale) else{
            if !waitOnEdge(hit,point:point,at:t,scale:scale){close()}
            return nil
        }
        resumed=waitingSince != nil;waitingSince=nil;visiblePoint=point;lastVisible=t
        if hit.pettingHead != nil {
            if provenRub, (0...0.24).contains(t-lastMotion) {extended=true}
            anchor=point;lastStrict=t;edge=false
        } else {
            if !edge {softEntries+=1};edge=true
        }
        return v
    }
}
