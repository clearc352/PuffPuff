import Foundation
import PuffPuffInteraction

/// All input here is a completed, still visible, same-eye click; no raw touch or global listeners.
struct EyeTouchFrame: Equatable {
    var active=false, dodging=false
    var lid=0.0, yaw=0.0, roll=0.0, shift=0.0, dip=0.0, tuck=0.0
    static let rest=Self()
    func face(over b:PetPose)->PetPose {
        guard lid>b.eyelidClosure else{return b}
        return PetPose(lean:b.lean,gaze:b.gaze,finDeflection:b.finDeflection,eyelidClosure:lid,
                       bellyCompression:b.bellyCompression,attention:b.attention,breathing:b.breathing,cheekPuff:b.cheekPuff)
    }
}

struct EyeTouchReflex {
    static let burst=1.25, blinkTime=0.22, dodgeTime=0.74, quietTime=1.55
    private var clicks:[Double]=[]
    private var at:Double?, next = -Double.infinity, direction=0.0
    private var dodge=false
    mutating func cancel(){self=Self()}
    mutating func click(_ side:PetEyeSide, at t:Double) {
        guard t.isFinite,t>=next,t >= (at ?? t) else{return}
        clicks.removeAll{t-$0>Self.burst};clicks.append(t)
        dodge=clicks.count>=3
        if dodge {next=t+Self.quietTime;clicks.removeAll(keepingCapacity:true)}
        // The authored +Z eye is screen-left in the front-facing pose. Yaw
        // turns the snout away from that cheek, not toward the clicking finger.
        direction=side == .left ? 1:-1;at=t
    }
    func frame(at t:Double)->EyeTouchFrame {
        guard let at,t.isFinite,t>=at else{return .rest}
        let x=t-at
        func step(_ a:Double,_ b:Double)->Double{
            let u=min(1,max(0,(x-a)/(b-a)));return u*u*(3-2*u)
        }
        guard x < (dodge ? Self.dodgeTime:Self.blinkTime) else{return .rest}
        if !dodge {
            return .init(active:true,lid:0.995*step(0,0.048)*(1-step(0.074,Self.blinkTime)))
        }
        let brace=step(0,0.081)*(1-step(0.14,0.40))
        let recoil=step(0.024,0.19)*(1-step(0.28,0.64))
        let settle=step(0.47,0.60)*(1-step(0.60,Self.dodgeTime))
        let peek=step(0.05,0.15)*(1-step(0.29,0.52))
        return .init(active:true,dodging:true,lid:max(0.99*brace,0.57*peek),
                     yaw:direction*(0.36*recoil-0.047*settle),
                     roll:direction*(-0.135*recoil+0.020*settle),
                     shift:direction*(0.012*recoil-0.0018*settle),dip: -0.007*brace,
                     tuck:0.46*brace)
    }
}
