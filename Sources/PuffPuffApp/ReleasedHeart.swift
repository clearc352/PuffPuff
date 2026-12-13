import Foundation

/// Presentation only. Has no input listener, timer, score or haptic performer.
struct ReleasedHeart {
    static let duration:TimeInterval=1.30
    struct Frame {
        let cue:RubBubbleCue
        let anchor:CGPoint
        let opacity:CGFloat
    }
    private var contact:(at:Double,point:CGPoint)?
    private var lastHeart:RubBubbleCue?
    private var release:(at:Double,point:CGPoint,heart:RubBubbleCue)?
    var isFading:Bool {release != nil}
    mutating func reset(){self=Self()}
    mutating func record(at t:Double,point:CGPoint) {
        guard t.isFinite,point.x.isFinite,point.y.isFinite else{reset();return}
        contact=(t,point)
    }
    mutating func didShow(_ cue:RubBubbleCue?) {
        guard let cue else{return}
        switch cue.kind {case .meeting,.rubbing,.paused:lastHeart=cue;default:break}
    }
    mutating func didLift(at event:Double,arrival:Double,visible:RubBubbleCue?) {
        defer{contact=nil;lastHeart=nil}
        guard release==nil else{return} // duplicate terminal batches do not extend the fade
        guard let contact, let heart=lastHeart, visible != nil,
              event.isFinite,arrival.isFinite,(0...0.20).contains(event-contact.at),
              (-0.001...0.12).contains(arrival-event) else{return}
        release=(arrival,contact.point,heart)
    }
    mutating func frame(at t:Double)->Frame? {
        guard let r=release else{return nil}
        let age=t-r.at
        guard age.isFinite,age < Self.duration else{reset();return nil}
        let x=max(0,age/Self.duration)
        return Frame(cue:r.heart,anchor:r.point,opacity:CGFloat(1-x*x*(3-2*x)))
    }
}
