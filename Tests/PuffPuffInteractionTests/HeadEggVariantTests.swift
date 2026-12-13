import Foundation
import simd
import Testing
@testable import PuffPuffInteraction

struct HeadEggVariantTests {
    @Test func unbiasedTicketsHaveAStableEqualSplit() {
        let middle = UInt64(1) << 63
        #expect(HeadEggVariant.choice(ticket:0) == .exhale)
        #expect(HeadEggVariant.choice(ticket:middle-1) == .exhale)
        #expect(HeadEggVariant.choice(ticket:middle) == .backflip)
        #expect(HeadEggVariant.choice(ticket:UInt64.max) == .backflip)
    }

    @Test func oldPerformanceDelegatesWithoutNumericChanges() {
        let v = HeadEggVariant.exhale
        let base = PetPose(lean:0.38,gaze:0.42,finDeflection:-0.17,eyelidClosure:0.43)
        #expect(v.visualDuration == HeadRhythmTimeline.visualDuration)
        for i in 0...300 {
            let t = Double(i)/100
            #expect(v.scale(at:t) == HeadRhythmTimeline.inflationScale(at:t))
            #expect(v.body(at:t) == HeadEggExhaleBody.frame(at:t))
            #expect(v.face(base:base,elapsed:t) == HeadEggExhaleFace.pose(base:base,elapsed:t))
            #expect(v.previewPose(at:t,toward:0.2) == HeadRhythmTimeline.pose(at:t,toward:0.2))
            #expect(v.presented(at:t,toward:0.2,from:base,settlingTo:.rest) ==
                        HeadRhythmTimeline.presented(at:t,toward:0.2,from:base,settlingTo:.rest))
        }
    }

    @Test func flipHasLocalBackwardRevolutionAndReturnsInPlaceWithoutInflation() {
        let v = HeadEggVariant.backflip, yaw = Float.pi/15
        let front = simd_quatf(angle:yaw,axis:[0,1,0]).act(SIMD3<Float>(0,0,1))
        let up = SIMD3<Float>(0,1,0)
        let side = simd_normalize(simd_cross(up,front))
        func q(_ t:Double) -> simd_quatf { v.body(at:t).localTurn(restingYaw:yaw) }
        #expect(q(0.10).act(front).y < -0.11) // anticipation moves down, not forwards through a cycle
        #expect(q(0.35).act(front).y > 0.77)
        #expect(simd_dot(q(0.51).act(up),up) < -0.9999)
        #expect(q(0.67).act(front).y < -0.78)
        #expect(simd_dot(q(0.85).act(front),front) > 0.995)
        for i in 0...133 {
            let t=Double(i)/100
            #expect(simd_distance(q(t).act(side),side) < 0.00001)
            #expect(v.body(at:t).lateral == 0 && v.body(at:t).railLift == 0)
            #expect(v.scale(at:t) == 1 && v.previewPose(at:t,toward:0.8) == .rest)
        }
        #expect(v.body(at:-0.01) == .neutral && v.body(at:v.visualDuration) == .neutral)
        #expect(v.body(at:0.17).finTarget > 0.8 && v.body(at:0.51).finTarget < -0.5)
        #expect(v.face(base:.rest,elapsed:0.95).eyelidClosure > 0.4)
    }

    @Test func flipHandsOffTheVisibleIdleShapeContinuously() {
        let idle=ExhaleBodyFrame(idlePitch:-0.23,height:0.009,stretch:0.021,lateral:-0.06,railLift:0.04)
        let v=HeadEggVariant.backflip
        func frame(_ time:Double)->ExhaleBodyFrame {idle.underlaying(v.body(at:time))}
        let start=frame(0),end=frame(v.visualDuration-0.000001),mid=frame(0.51)
        #expect(start.axes == idle.axes && start.pitch == idle.pitch && start.height == idle.height)
        #expect(start.lateral == idle.lateral && start.railLift == idle.railLift)
        #expect(simd_distance(end.axes,idle.axes) < 0.00001 && abs(end.pitch-idle.pitch) < 0.00001)
        #expect(abs(end.height-idle.height)<0.00001 && abs(end.lateral-idle.lateral)<0.00001)
        #expect(mid.pitch == 0 && mid.lateral == 0 && mid.railLift == 0)
        let old=idle.underlaying(HeadEggVariant.exhale.body(at:0))
        #expect(old.axes == .one && old.pitch == 0 && old.height == 0)
    }

    @Test func selectOnlyAtRealCrossingAndNeverDuringDrawPreviewLiftOrReset() {
        var total = 0
        var s = HeadPettingSession(crescendo:true) {
            total += 1; return total == 1 ? .backflip : .exhale
        }
        var t=10.0, finger=1
        func rub(_ seconds:Double) {
            for i in 0..<Int(seconds*60) {
                t += 1/60.0
                let c=TouchContact(identity:finger,x:0.5+0.055*sin(Double(i)/60*2 * .pi/0.9),y:0.5)!
                _=s.consume(.init(uptime:t,contact:c),headHit:0.4,allowsFeedback:false)
                _=s.advance(at:t)
                for v:HeadEggVariant in [.exhale,.backflip] { _=v.body(at:t); _=v.previewPose(at:0.3,toward:0) }
            }
        }
        func lift() {
            t += 0.02; _=s.consume(.init(uptime:t,end:.released),headHit:nil,allowsFeedback:false)
            finger += 1; t += 0.1
        }
        rub(3.5); #expect(total == 0 && s.celebrationVariant == nil)
        rub(3.5); #expect(s.celebrationVariant == .backflip && total == 1)
        lift(); s.reset(at:t); #expect(s.celebrationVariant == nil && s.celebrationGeneration == 1)
        rub(3.9); lift(); rub(3.9); #expect(total == 1)
        lift(); t += 60; _=s.advance(at:t)
        rub(3.9); lift(); rub(3.9)
        #expect(total == 2 && s.celebrationVariant == .exhale && s.celebrationGeneration == 2)
    }

    @Test func oneWayStrokeAcknowledgesBeforeScoringButHoverAndStaticTouchCannotAdvance() {
        var s = HeadPettingSession(crescendo:true)
        var t=10.0, onset:Double?, fin=0.0, gaze=0.0
        func sample(_ x:Double) -> PetPose {
            t+=1/60.0
            _=s.consume(.init(uptime:t,contact:TouchContact(identity:1,x:x,y:0.5)),headHit:0.8,allowsFeedback:false)
            if s.lastFeedbackOpportunity == .onset {onset=t}
            return s.advance(at:t)
        }
        #expect(s.advance(at:t) == .rest)
        for _ in 0..<18 { #expect(sample(0.5) == .rest) }
        for i in 1...20 {
            let p=sample(0.5+0.001*Double(i))
            fin=max(fin,p.finDeflection);gaze=max(gaze,p.gaze)
        }
        #expect(onset != nil && fin > 0.48 && gaze > 0.36)
        #expect(s.qualifyingSeconds == 0 && s.qualifyingBouts == 0 && s.stage == .calm)
        for _ in 0..<150 { _=sample(0.52) }
        #expect(s.advance(at:t) == .rest && s.qualifyingSeconds == 0 && s.celebrationGeneration == 0)
    }
}
