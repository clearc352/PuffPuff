import Foundation
import Testing
@testable import PuffPuffInteraction

struct ReachableHeadRubTests {
    private struct Run {
        var s = HeadPettingSession()
        var t = 100.0
        var id = 1
        var eggAt: Double?
        var requests = 0
        var invalidDuringLiveTriplet = 0
        mutating func point(_ x: Double, _ y: Double = 0.5, dt: Double = 1/60.0, hit: Double? = 0.25) {
            t += dt
            let c = TouchContact(identity:id, x:x, y:y)!
            if s.consume(.init(uptime:t, contact:c), headHit:hit, allowsFeedback:true) { requests += 1 }
            _ = s.advance(at:t)
            if eggAt == nil { eggAt = s.celebrationBeganAt }
            if let eggAt, t-eggAt >= 0, t-eggAt <= 0.535, !s.hasFreshRubMotion(at:t) {
                invalidDuringLiveTriplet += 1
            }
        }
        mutating func lift(gap: Double = 0.18, cancel: Bool = false) {
            t += 0.006
            _ = s.consume(.init(uptime:t, end:cancel ? .cancelled : .released), headHit:nil, allowsFeedback:true)
            t += gap; _ = s.advance(at:t); id += 1
        }
        mutating func arc(_ sec: Double, hz: Double = 60, radius: Double = 0.022, period: Double = 0.92,
                          vertical: Bool = false, hit: Double? = 0.25) {
            for i in 0..<Int(sec * hz) {
                let q = radius * sin(Double(i) / hz * 2 * .pi / period)
                point(vertical ? 0.5 : 0.5+q, vertical ? 0.5+q : 0.5, dt:1/hz, hit:hit)
            }
        }
    }

    @Test func smallNaturalBackAndForthReachesDelightAcrossTwoHonestContactsAtNormalRates() {
        // These are normalized trackpad motions; 100%/80% geometric input is tested
        // in the real window, not imitated with an invented screen-size multiplier.
        for hz in [30.0, 60, 120] {
            for radius in [0.017, 0.024] {
                var a = Run()
                a.arc(3.35, hz:hz, radius:radius, period:0.9, vertical:true)
                #expect(a.s.qualifyingBouts == 1 && a.s.qualifyingSeconds > 2.20)
                #expect(a.s.celebrationGeneration == 0)
                let before = a.s.qualifyingSeconds
                a.lift()
                #expect(a.s.progressState == .waitingForContact && a.s.qualifyingSeconds == before && !a.s.hasFreshRubMotion(at:a.t))
                a.arc(4.6, hz:hz, radius:radius, period:0.9)
                #expect(a.s.qualifyingSeconds == HeadPettingSession.eggQualifyingSeconds && a.s.qualifyingBouts == 2 && a.s.celebrationGeneration == 1)
                #expect(a.s.stage == .delighted && a.s.nextMilestone == nil)
                let wall = (a.eggAt ?? .infinity) - 100
                #expect((5.0...6.3).contains(wall))
                #expect(a.invalidDuringLiveTriplet == 0)
                print("Synthetic 2-bout fixture: \(Int(hz))Hz radius=\(radius) reached at \(String(format:"%.2f", wall))s")
            }
        }
    }

    @Test func clearlySlowerSmallReturnsCanQualifyWithoutAnOnsetOrAnArtificialReversal() {
        var a = Run()
        a.arc(4.0, radius:0.018, period:1.35)
        #expect(a.s.qualifyingBouts == 1 && a.s.qualifyingSeconds > 2)
        a.lift(gap:0.47); a.arc(5.0, radius:0.018, period:1.35)
        #expect(a.s.celebrationGeneration == 1 && a.s.qualifyingBouts == 2)
        var straight = Run()
        for i in 0..<241 { straight.point(0.4 + Double(i)*0.0005) }
        #expect(straight.s.progressState == .findingReturnStroke && straight.s.qualifyingSeconds == 0 && straight.s.qualifyingBouts == 0)
    }

    @Test func twoTapsDropoutsClicksOrNoiseDoNotFillTheScore() {
        var a = Run()
        for _ in 0..<35 { a.point(0.50); a.lift(gap:0.01) }
        for i in 0..<180 { a.point(0.5 + (i.isMultiple(of:2) ? 0.0035 : -0.0035)) }
        a.lift()
        for i in 0..<70 { a.point(0.5+0.035*sin(Double(i)*0.2), dt:0.13) }
        a.lift()
        for i in 0..<100 { a.point(i.isMultiple(of:2) ? 0.20 : 0.80) }
        a.lift(); a.arc(2,hit:nil) // definite exit or physical-button arbitration
        #expect(a.s.progressState == .needsFreshLift && a.s.qualifyingBouts == 0 && a.s.qualifyingSeconds == 0)
        a.arc(3) // not a fresh landing
        #expect(a.s.celebrationGeneration == 0 && a.s.qualifyingSeconds == 0 && a.requests == 0)
        a.lift(); a.arc(1.7); let prior = a.s.qualifyingSeconds
        // One interrupted scoring streak cannot mint a new bout or count a 140ms missing interval.
        for i in 0..<20 { a.point(0.5+0.016*sin(Double(i)*0.4),dt:0.14) }
        #expect(a.s.qualifyingSeconds == prior && a.s.qualifyingBouts == 1 && !a.s.hasFreshRubMotion(at:a.t))
    }

    @Test func singleContactCrossingUsesFourPointFiveCreditedSecondsOnDifferingNaturalTraces() {
        let peak = HeadPettingSession.eggQualifyingSeconds
        #expect(peak == 4.5 && HeadPettingSession.eggCooldownSeconds == 45)
        for (hz, radius, period, vertical) in [(30.0,0.017,0.9,false),(60,0.024,0.9,false),
                                               (120,0.019,0.85,true),(60,0.018,1.35,true)] {
            var a = Run(s:HeadPettingSession(crescendo:true))
            var before = 0.0
            for i in 0..<Int(9*hz) where a.eggAt == nil {
                before = a.s.qualifyingSeconds
                if a.s.stage == .pleased {
                    #expect(a.s.nextMilestone == HeadPettingMilestone(stage:.delighted,seconds:peak,bouts:1))
                }
                let q=radius*sin(Double(i)/hz*2 * .pi/period)
                a.point(vertical ? 0.5 : 0.5+q, vertical ? 0.5+q : 0.5,dt:1/hz)
            }
            let wall = (a.eggAt ?? .infinity)-100.0
            #expect(before < peak && a.s.qualifyingSeconds == peak)
            #expect(a.s.celebrationGeneration == 1 && a.s.qualifyingBouts == 1 && a.s.nextMilestone == nil)
            #expect(!a.s.isEggRearmed && abs(a.s.celebrationCooldownRemaining(at:a.t) - 45) < 1e-9)
            #expect((peak...8.4).contains(wall))
            print("Synthetic 1-bout fixture:",Int(hz),"Hz; radius",radius,"period",period,"vertical",vertical,"earned",peak,"wall",wall)
        }
    }

    @Test func expirationIsNotARewardAndTheSameParkedFingerMayProveANewCycleWithoutAnyLift() {
        var a = Run()
        a.arc(7)
        let first=a.eggAt ?? .infinity
        #expect(a.s.celebrationGeneration == 1 && !a.s.isEggRearmed)
        #expect(a.s.celebrationCooldownRemaining(at:first+44.99) > 0)
        #expect(a.s.celebrationCooldownRemaining(at:first+45) == 0)
        // Keep publishing actual but stationary samples: there is never a release nor a new finger.
        for _ in 0..<3100 {a.point(0.5)}
        #expect(a.s.hasActiveContact && a.s.stage == .calm && a.s.isEggRearmed)
        #expect(a.s.qualifyingSeconds == 0 && a.s.qualifyingBouts == 0 && a.s.celebrationGeneration == 1)
        a.arc(3.4)
        #expect(a.s.qualifyingSeconds < 4.5 && a.s.celebrationGeneration == 1)
        a.arc(4)
        #expect(a.s.celebrationGeneration == 2 && a.s.stage == .delighted)
    }

    @Test func onlyAFreshQualifiedCrossingAfterTheActual45SecondDeadlineIsEligible() {
        // Binary-exact sample times, so the input shape and scored time match at each clock origin.
        let step=1.0/64
        for offset in [-step,step] {
            var a = Run()
            func sample(_ i:Int, _ a:inout Run) {
                a.point(0.5+0.022*sin(Double(i)*step*2 * .pi/0.92),dt:step)
            }
            for i in 0..<480 where a.eggAt == nil {sample(i,&a)}
            guard let first=a.eggAt else { Issue.record("first fixture did not earn");return }
            let duration=first-100
            a.lift(gap:0.01)
            a.t=first+HeadPettingSession.eggCooldownSeconds-duration+offset
            _=a.s.advance(at:a.t)
            #expect(a.s.qualifyingSeconds==0 && a.s.celebrationGeneration==1)
            var crossing:Double?
            for i in 0..<480 {
                let before=a.s.stage
                sample(i,&a)
                if before != .delighted && a.s.stage == .delighted {crossing=a.t}
            }
            #expect(crossing == first+45+offset)
            #expect(a.s.stage == .delighted && a.s.celebrationGeneration == (offset>0 ? 2 : 1))
            if offset<0 { #expect(a.s.celebrationCooldownRemaining(at:a.t)==0 && !a.s.isEggRearmed) }
        }
    }

    @Test func stayingAtApexDoesNotReplayAt45SecondsAndResetCannotBypassCooldown() {
        var a = Run()
        a.arc(57)
        #expect(a.s.celebrationGeneration == 1 && a.s.celebrationCooldownRemaining(at:a.t) == 0 && !a.s.isEggRearmed)
        var b=Run()
        b.arc(6.4)
        let remaining=b.s.celebrationCooldownRemaining(at:b.t)
        b.s.reset(at:b.t)
        #expect(b.s.qualifyingSeconds == 0 && b.s.qualifyingBouts == 0)
        #expect(b.s.celebrationCooldownRemaining(at:b.t) == remaining)
        b.arc(7)
        #expect(b.s.stage == .delighted && b.s.celebrationGeneration == 1 && b.s.celebrationBeganAt == nil)
    }
}
