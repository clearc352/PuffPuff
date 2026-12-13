import Foundation
import simd

enum PetEyeSide: Equatable { case left, right }
enum BrowCarry { case blank, strict, near, far }

/// The original texture is retained. Offsets affect only vertices in the two authored eye patches.
enum PetEyePatch {
    static let maxX: Float = 0.031, maxY: Float = 0.022
    static func influence(_ p: SIMD3<Float>) -> Float {
        guard p.x > 0.30 else { return 0 }
        let radius = simd_length(SIMD2((abs(p.z)-0.21)/0.090, (p.y-0.028)/0.082))
        func smooth(_ x:Float)->Float {let t=min(max(x,0),1);return t*t*(3-2*t)}
        return smooth((p.x-0.30)/0.045) * (1-smooth((radius-0.45)/0.6))
    }
    // Keep the two eye-relative axes identical for native picking and the
    // touch-only brow. The Z sign identifies the original eye on the model.
    private static func eyeOffset(_ p:SIMD3<Float>, gaze:Float, look:SIMD2<Float>) -> SIMD2<Float> {
        [p.z + 0.042*gaze + maxX*look.x, p.y - 0.028 - maxY*look.y]
    }

    /// A blink is not permission to pet an eye. Leave a small rim around the
    /// open lid at both its resting position and the currently displayed gaze.
    static func protectsBrow(_ p:SIMD3<Float>, gaze:Float, look:SIMD2<Float>) -> Bool {
        guard p.x > 0.30, p.y < 0.111 else {return false}
        func inside(_ v:SIMD2<Float>) -> Bool {
            simd_length_squared(SIMD2((abs(v.x)-0.21)/0.065, v.y/0.061)) <= 1
        }
        return inside(eyeOffset(p,gaze:0,look:.zero)) || inside(eyeOffset(p,gaze:gaze,look:look))
    }

    // Inscribed patch, not the generous influence region. Eyelid & ordinary gaze are
    // expressed on the actual painted face; pick the displayed, not the neutral, location.
    static func side(at p:SIMD3<Float>, gaze:Float, closure:Float, look:SIMD2<Float>) -> PetEyeSide? {
        guard p.x > 0.329, closure < 0.82 else {return nil}
        let v=eyeOffset(p,gaze:gaze,look:look)
        let height=max(0.18,1-0.94*closure)
        let y=v.y/height
        guard simd_length_squared(SIMD2((abs(v.x)-0.21)/0.047,y/0.052)) < 1 else {return nil}
        return v.x>0 ? .left : .right
    }
}
struct EyePress {
    let eye:PetEyeSide
    let down:CGPoint
    private(set) var eligible=true
    mutating func sample(_ point:CGPoint, eye current:PetEyeSide?, visible:Bool) {
        if !visible || current != eye || hypot(point.x-down.x,point.y-down.y)>=5 {eligible=false}
    }
}
struct EyeFollow {
    private var since:Double?
    var isActive:Bool {since != nil}
    private var last:Double?
    private var value=SIMD2<Float>.zero
    mutating func begin(at time:Double){ guard time.isFinite else{return};since=time;if last==nil{last=time} }
    mutating func cancel(){self=Self()}
    mutating func advance(at time:Double,target raw:SIMD2<Float>,allowed:Bool)->SIMD2<Float>{
        guard allowed,let since,time>=since,time<since+3.30,time.isFinite,raw.x.isFinite,raw.y.isFinite else{cancel();return .zero}
        let dt=min(max(time-(last ?? time),0),0.25);last=time
        let target=raw/max(1,simd_length(raw))
        if time-since<=3 { value += (target-value)*Float(1-exp(-dt/0.082));return value }
        let t=Float(min(1,(time-since-3)/0.30));return value*(1-t*t*(3-2*t))
    }
}


