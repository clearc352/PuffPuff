import Foundation
import Testing
@testable import PuffPuffInteraction

struct HeadRubFeedbackTests {
    struct Hand {
        var state = HeadPettingSession(crescendo: true, selectEgg: { .exhale })
        var t = 100.0
        var point=0.5
        var id=17
        mutating func move(_ p:Double, hit:Double?=0.3, edge:Bool=false, dt:Double=1/60.0) {
            point=p; t+=dt
            _=state.consume(.init(uptime:t,contact:TouchContact(identity:id,x:p,y:0.5)!),
                              headHit:hit,allowsFeedback:false,pauseAtEdge:edge)
            _=state.advance(at:t)
        }
        var read: HeadRubFeedbackSnapshot {state.rubFeedback(at:t)}
    }

    @Test func guidanceDistinguishesAcknowledgementFromCreditAndWorksWithHapticsOff() {
        var a=Hand()
        #expect(a.read.phase == .idle)
        a.move(0.50)
        #expect(a.read.phase == .contact)
        for n in 1...14 {a.move(0.50+Double(n)*0.001)}
        #expect(a.read.phase == .moving && a.read.effectiveSeconds == 0 && a.read.fraction == 0)
        for n in 15...49 {a.move(0.50+Double(n)*0.001)}
        #expect(a.read.phase == .returnSuggested && a.read.effectiveSeconds == 0)
        for n in 1...15 {a.move(0.549-Double(n)*0.001)}
        #expect(a.read.phase == .active && (0.20..<0.45).contains(a.read.effectiveSeconds))
        #expect(a.read.effectiveSeconds == a.state.qualifyingSeconds && a.state.lastFeedbackEvent == nil)
        var previous=a.read.effectiveSeconds
        for n in 1...100 {
            a.move(0.534-0.015*sin(Double(n)/60*2 * .pi/1.1))
            #expect(a.read.effectiveSeconds >= previous)
            #expect(a.read.effectiveSeconds <= a.t-100)
            #expect(a.read.fraction == a.read.effectiveSeconds / 4.5)
            previous=a.read.effectiveSeconds
        }
    }

    @Test func aQuietTurnAndTheAuthorizedEdgePauseKeepTheSameScoreButNeverEarnOnTheirOwn() {
        var a=Hand()
        for i in 0...100 {a.move(0.5 + 0.023*sin(Double(i)/60*2 * .pi/0.9))}
        let earned=a.read.effectiveSeconds, p=a.point
        #expect(a.read.phase == .active)
        for _ in 0..<8 {a.move(p)}
        #expect(a.read.phase == .active && a.read.effectiveSeconds == earned)
        for _ in 0..<30 {a.move(p)}
        #expect(a.read.phase == .paused && a.read.effectiveSeconds == earned)
        for i in 0...11 {a.move(p+Double(i)*0.003,hit:nil,edge:true)}
        #expect(a.read.phase == .edgeGrace && a.read.effectiveSeconds == earned)
        a.move(0.54)
        #expect(a.read.effectiveSeconds == earned && a.read.phase != .active)
        for i in 1..<100 {a.move(0.54+0.021*sin(Double(i)/60*2 * .pi/0.92))}
        #expect(a.read.phase == .active && a.read.effectiveSeconds>earned+1.0)
        a.move(a.point,hit:nil)
        #expect(a.read.phase == .needsFreshLift)
        let lost=a.read.effectiveSeconds
        for i in 0..<95 {a.move(0.5+0.021*sin(Double(i)/60*2 * .pi/0.92))}
        #expect(a.read.phase == .needsFreshLift && a.read.effectiveSeconds == lost)
    }

    @Test func oneWayParkFastJitterAndCompetingFingersCannotBuyAnAward() {
        var drift=Hand(), hold=Hand(), jitter=Hand(), swipe=Hand(), identity=Hand()
        var advised=false
        for i in 0..<520 {
            drift.move(0.35+Double(i)*0.0007)
            // Changing the hit (or moving the pet underneath a motionless finger)
            // is not a physical stroke.
            hold.move(0.51,hit:0.8*sin(Double(i)/18))
            jitter.move(0.50+(i.isMultiple(of:2) ? 0.0034 : -0.0034))
            let n=i%21
            swipe.move(0.35+Double(n)*0.018)
            advised = advised || swipe.read.phase == .tooFast
            if i==4 {identity.id=42}
            identity.move(0.50+0.03*sin(Double(i)/60*2 * .pi/0.83))
        }
        #expect(advised && drift.read.phase == .returnSuggested)
        for x in [drift,hold,jitter,swipe,identity] {
            #expect(x.read.effectiveSeconds == 0 && x.state.celebrationGeneration == 0)
        }
        #expect(identity.read.phase == .needsFreshLift && hold.read.phase == .contact)
    }
}
