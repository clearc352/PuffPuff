import Foundation
import PuffPuffInteraction

/// Visual-only receipt of an actually routed raw belly/cheek contact. Strokes are
/// read from the belly's existing recognizer; no independent score or running clock.
struct BellyWaveTrail {
    struct Frame {
        let lines:Int
        let anchor:CGPoint
        let opacity:CGFloat
        let fading:Bool
    }
    static let duration=1.30
    static let fullWaveHold=0.44
    static func lines(seconds:Double, turns:Int)->Int {
        // Three ripples give early visual confirmation of an intentional return,
        // not near-completion of the separately earned belly award.
        BellyTickleSession.comfortStage(seconds:seconds,turns:turns)
    }
    private var sample:(id:Int,time:Double,anchor:CGPoint,lines:Int)?
    private var fade:(time:Double,anchor:CGPoint,lines:Int)?
    var isFading:Bool {fade != nil}
    mutating func suspend(){sample=nil;fade=nil}
    mutating func record(id:Int,at t:Double,arrival:Double,anchor:CGPoint,seconds:Double,turns:Int) {
        guard t.isFinite,arrival.isFinite,(-0.002...0.15).contains(arrival-t),
              seconds.isFinite,seconds>=0,anchor.x.isFinite,anchor.y.isFinite else{suspend();return}
        if let prev=sample,prev.id==id,t<prev.time {return}
        let lines=Self.lines(seconds:seconds,turns:turns)
        sample=(id,t,anchor,lines);fade=nil
    }
    mutating func lift(at t:Double,arrival:Double,shown:RubBubbleCue?) {
        guard !isFading else{return}
        defer{sample=nil}
        guard let sample,let shown,shown.kind == .bellyWaves,
              (1...3).contains(shown.ticks),t.isFinite,arrival.isFinite,
              (0...0.20).contains(t-sample.time),(-0.002...0.12).contains(arrival-t) else{return}
        // Freeze the glyph that actually reached the panel, not a newly computed stage.
        fade=(arrival,sample.anchor,shown.ticks)
    }
    mutating func frame(at t:Double)->Frame? {
        if let f=fade {
            let age=t-f.time
            let hold=f.lines==3 ? Self.fullWaveHold : 0
            guard age.isFinite,age>=0,age<hold+Self.duration else{suspend();return nil}
            let x=max(0,age-hold)/Self.duration
            return .init(lines:f.lines,anchor:f.anchor,opacity:CGFloat(1-x*x*(3-2*x)),fading:true)
        }
        guard let sample else{return nil}
        let age=t-sample.time
        guard age.isFinite,(-0.002...0.20).contains(age) else{suspend();return nil}
        return .init(lines:sample.lines,anchor:sample.anchor,opacity:1,fading:false)
    }
}
