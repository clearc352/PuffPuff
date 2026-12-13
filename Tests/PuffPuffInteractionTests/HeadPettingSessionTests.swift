import Foundation
import Testing

@testable import PuffPuffInteraction

struct HeadPettingSessionTests {
    private struct Trial {
        var s = HeadPettingSession(selectEgg: { .exhale })
        var time = 100.0
        var requests = 0
        var events: [(HeadPettingFeedback, Double)] = []
        var id = 7
        var last = PetPose.rest
        var upperStage = HeadPettingStage.calm

        mutating func sample(_ x: Double, _ y: Double = 0.5, hit: Double? = 0.65, allows: Bool = true,
                             dt: Double = 1.0 / 60) {
            time += dt
            let touch = TouchContact(identity: id, x: x, y: y)!
            if s.consume(TouchSnapshot(uptime: time, contact: touch), headHit: hit, allowsFeedback: allows) {
                requests += 1
                if let event = s.lastFeedbackEvent { events.append((event, time)) }
            }
            last = s.advance(at: time)
            if s.stage.rawValue > upperStage.rawValue { upperStage = s.stage }
        }

        mutating func lift(_ kind: TouchSnapshot.End = .released) {
            time += 0.01
            if s.consume(TouchSnapshot(uptime: time, end: kind), headHit: nil, allowsFeedback: true) {
                requests += 1
                if let event = s.lastFeedbackEvent { events.append((event, time)) }
            }
            last = s.advance(at: time)
        }

        mutating func rub(_ seconds: Double, fps: Double = 60, hit: Double? = 0.65, allows: Bool = true,
                          vertical: Bool = false) {
            for i in 0..<Int((seconds * fps).rounded()) {
                let q = 0.5 + 0.061 * sin(Double(i) / fps * 2 * .pi / 0.90)
                if vertical { sample(0.5, q, hit: hit, allows: allows, dt: 1 / fps) }
                else { sample(q, hit: hit, allows: allows, dt: 1 / fps) }
            }
        }
    }

    @Test func continuousFeedbackStartsEarlierOnAShortGentleGlide() {
        for fps in [30.0, 60, 120] {
            var tuned = Trial(s: HeadPettingSession(continuousFeedback: true))
            var old = Trial()
            let start = tuned.time
            for step in 0..<Int(fps * 0.55) {
                let x = 0.5 + 0.041 * Double(step) / fps
                tuned.sample(x, dt: 1 / fps)
                old.sample(x, dt: 1 / fps)
            }
            #expect(tuned.events.map { $0.0 } == [.onset])
            #expect((tuned.events.first?.1 ?? .infinity) - start < 0.24)
            #expect((tuned.events.first?.1 ?? .infinity) < (old.events.first?.1 ?? .infinity))
            #expect(tuned.s.qualifyingBouts == 0)
        }
    }

    @Test func continuousFeedbackFollowsMotionNotParkingOrOneWayMovement() {
        var t = Trial(s: HeadPettingSession(continuousFeedback: true))
        t.rub(2.75)
        #expect(t.events.filter { $0.0 == .continued }.count >= 2)
        #expect(zip(t.events, t.events.dropFirst()).allSatisfy { $1.1 - $0.1 >= 0.70 })
        let n = t.requests
        let x = 0.5 + 0.061 * sin(164.0 / 60 * 2 * .pi / 0.90)
        for _ in 0..<180 { t.sample(x) }
        t.lift()
        #expect(t.requests == n)
        var oneWay = Trial(s: HeadPettingSession(continuousFeedback: true))
        for i in 0..<150 { oneWay.sample(0.4 + 0.00085 * Double(i)) }
        #expect(oneWay.events.map { $0.0 } == [.onset])
        #expect(oneWay.s.qualifyingSeconds == 0)
    }

    @Test func continuousFeedbackStopsOnExitAndReservesTheEgg() {
        var exited = Trial(s: HeadPettingSession(continuousFeedback: true))
        exited.rub(1.3)
        let prior = exited.requests
        exited.sample(0.5, hit: nil)
        exited.rub(2)
        #expect(exited.requests == prior)
        var egg = Trial(s: HeadPettingSession(continuousFeedback: true))
        egg.rub(3.15)
        egg.lift()
        egg.rub(3.9)
        #expect(egg.s.celebrationGeneration == 1)
        if let beginning = egg.s.celebrationBeganAt {
            #expect(egg.events.allSatisfy { $0.1 <= beginning - 0.70 || $0.1 >= beginning + HeadRhythmTimeline.duration })
        } else {
            // Using a shorter second bout below observes the protection at the exact transition.
            var short = Trial(s: HeadPettingSession(continuousFeedback: true))
            short.rub(3.15)
            short.lift()
            for i in 0..<240 where short.s.celebrationGeneration == 0 {
                short.sample(0.5 + 0.061 * sin(Double(i) / 60 * 2 * .pi / 0.90))
            }
            #expect(short.s.isCelebrating)
            #expect(short.time - (short.events.last?.1 ?? -.infinity) >= 0.70)
        }
    }

    @Test func crescendoTracksEarnedMotionNotAClockAndDoesNotBackfillMutedBeats() {
        for fps in [30.0,60,120] {
            var t = Trial(s: HeadPettingSession(crescendo:true))
            let start = t.time
            var repeats:[(Double, Double)] = []
            var previous = start
            for i in 0..<Int(fps * 6.6) {
                let n=t.requests
                t.sample(0.5 + 0.061*sin(Double(i)/fps*2 * .pi/0.9),dt:1/fps)
                if t.requests>n {
                    if t.s.lastFeedbackEvent == .continued {repeats.append((t.s.qualifyingSeconds,t.time-previous))}
                    previous=t.time
                }
            }
            #expect((t.events.first?.1 ?? .infinity) - start < 0.24)
            let early = repeats.filter{$0.0 <= 1.6}.map{$0.1}
            let middle = repeats.filter{(1.7...2.95).contains($0.0)}.map{$0.1}
            let upper = repeats.filter{$0.0 >= 3.2 && $0.0 < HeadPettingSession.eggQualifyingSeconds}.map{$0.1}
            #expect(early.count >= 1 && middle.count >= 1 && upper.count >= 1)
            #expect((early.min() ?? 0) > (middle.max() ?? .infinity))
            #expect((middle.min() ?? 0) > (upper.max() ?? .infinity))
            #expect(upper.allSatisfy{(0.42...0.57).contains($0)})
            #expect(t.s.celebrationGeneration == 1) // one sustained bout unlocks exactly one finale
            let at=t.requests, stationaryX=0.5 + 0.061*sin(Double(Int(fps*6.6)-1)/fps*2 * .pi/0.9)
            for _ in 0..<Int(fps*0.9) {t.sample(stationaryX,dt:1/fps)}
            t.lift()
            for _ in 0..<Int(fps*0.75){t.sample(0.5,dt:1/fps)}
            #expect(at == t.requests)
        }
        var muted=Trial(s: HeadPettingSession(crescendo:true))
        for i in 0..<125 {
            muted.sample(0.5+0.061*sin(Double(i)/60*2 * .pi/0.9),allows:false)
            if muted.s.lastFeedbackOpportunity == .continued {
                let i2=i+1
                muted.sample(0.5+0.061*sin(Double(i2)/60*2 * .pi/0.9),allows:true)
                #expect(muted.requests == 0)
                return
            }
        }
        Issue.record("No ordinary repeat during muted qualifying motion")
    }

    @Test func crescendoLeavesRoomForApexAtDifferentContactsTimes() {
        for seconds in [1.2,2.0,3.15,4.2,4.6] {
            var x=Trial(s: HeadPettingSession(crescendo:true))
            x.rub(seconds); x.lift()
            for i in 0..<460 where x.s.celebrationGeneration==0 {
                x.sample(0.5+0.061*sin(Double(i)/60*2 * .pi/0.9))
            }
            #expect(x.s.isCelebrating)
            #expect(x.time-(x.events.last?.1 ?? x.time) >= 0.16)
        }
    }
    @Test func authenticGentleBoutsProgressWithAndWithoutIndependentLifts() {
        var t = Trial()
        t.rub(1.9, vertical: true)
        #expect(t.s.stage == .curious && t.s.bouts == 1 && t.requests == 1)
        #expect(t.last.gaze > 0.15)
        t.rub(1.68, vertical: true)
        #expect(t.s.stage == .pleased && t.s.bouts == 1 && t.requests == 2)
        #expect(t.last.eyelidClosure > 0.30)
        t.lift()
        t.time += 0.75 // make room for this independent contact's onset after "pleased"
        for i in 0..<60 {t.sample(0.47 + Double(i)*0.00065)} // one-way, zero credit
        t.rub(3.6)
        #expect(t.s.stage == .delighted && t.s.bouts == 2 && t.requests == 4)
        #expect(t.events.map { $0.0 } == [.onset, .stage(.pleased), .onset, .stage(.delighted)])
        #expect(zip(t.events, t.events.dropFirst()).allSatisfy { $1.1 - $0.1 >= 0.70 })
        var one = Trial()
        one.rub(22)
        #expect(one.s.stage == .delighted && one.s.bouts == 1 && one.requests == 2 && one.s.celebrationGeneration == 1)
    }

    @Test func eventRateCannotBuyHappinessAndStationaryOrOneWaySweepsEarnNothing() {
        var slow = Trial()
        var fast = Trial()
        slow.rub(4, fps: 30)
        fast.rub(4, fps: 120)
        #expect(abs(slow.s.happiness - fast.s.happiness) < 0.35)
        var t = Trial()
        for i in 0..<120 { t.sample(0.5 + (i.isMultiple(of: 2) ? -0.0007 : 0.0007)) }
        #expect(t.requests == 0) // quiet landing and subthreshold noise do not pulse
        for i in 0..<100 { t.sample(0.5 + Double(i) * 0.0027) }
        #expect(t.s.happiness == 0 && t.events.map { $0.0 } == [.onset] && t.last == .rest)
        t.lift()
        for i in 0..<180 { t.sample(i.isMultiple(of: 2) ? 0.13 : 0.87) }
        #expect(t.s.stage == .calm && t.requests == 1) // fast swipes contributed zero new requests
        t.lift()
        t.time += 4
        #expect(t.s.advance(at: t.time) == .rest) // no input, including pointer hover
    }

    @Test func grazingInFromOutsideAHeadExitOrDraggingWaitForAnEntirelyNewContact() {
        var t = Trial()
        t.sample(0.5, hit: nil)
        t.rub(3)
        #expect(!t.s.hasActiveContact && t.requests == 0)
        t.lift()
        t.rub(2)
        let before = t.s.happiness
        #expect(before > 1 && t.requests == 1)
        t.sample(0.5, hit: nil)
        t.rub(2)
        #expect(t.s.happiness == before && t.requests == 1)
        t.lift()
        t.sample(0.5)
        t.s.cancel(at: t.time) // drag captured, even if no new raw sample is due
        t.rub(2)
        #expect(t.s.happiness == before && !t.s.hasActiveContact && t.requests == 1)
        t.time += 60
        _ = t.s.advance(at: t.time)
        #expect(t.s.happiness == 0 && t.s.stage == .calm) // cancellation doesn't freeze the decay clock
    }

    @Test func multifingerCancellationIdentityChangesAndSourceGapsCannotReopenSameBout() {
        var t = Trial()
        t.sample(0.5)
        t.lift(.cancelled) // normalized multi-touch
        t.rub(2)
        #expect(t.requests == 0 && !t.s.hasActiveContact)
        t.lift()
        t.sample(0.5)
        t.id += 1
        t.rub(2)
        #expect(t.requests == 0 && !t.s.hasActiveContact)
        t.lift()
        t.sample(0.5)
        t.time += 0.30
        _ = t.s.advance(at: t.time)
        t.rub(2)
        #expect(t.requests == 0 && !t.s.hasActiveContact)
        t.lift()
        t.rub(2)
        #expect(t.requests == 1 && t.s.hasActiveContact)
    }

    @Test func disabledOrOverlappingHapticOpportunitiesExpireWithoutADeferredSecondRequest() {
        var t = Trial()
        t.rub(1.4, allows: false)
        t.rub(1.2, allows: true)
        #expect(t.requests == 0 && t.s.bouts == 1)
        t.lift()
        // End each contact just after it qualifies; requests from adjacent bouts still share a minimum gap.
        let start = t.time
        while t.requests == 0 && t.time - start < 2 {
            let q = 0.5 + 0.05 * sin((t.time - start) * 2 * .pi / 0.42)
            t.sample(q)
        }
        #expect(t.requests == 1)
        t.lift()
        let next = t.time
        while t.time - next < 0.85 {
            t.sample(0.5 + 0.05 * sin((t.time - next) * 2 * .pi / 0.42))
        }
        #expect(t.requests == 1) // the second bout qualified inside the gate, it is never replayed
    }

    @Test func firstGentleDirectionalStrokeConfirmsBeforeAnyReversalOrMoodScore() {
        for hz in [30.0, 60.0, 120.0] {
            for sign in [-1.0, 1.0] {
                for speed in [0.08, 0.18, 0.37] {
                    var t = Trial()
                    let landing = t.time + 1 / hz
                    for i in 0...Int(hz * 0.6) {
                        let d = sign * Double(i) / hz * speed
                        t.sample(0.5 + 0.8 * d, 0.5 + 0.6 * d, dt: 1 / hz)
                    }
                    #expect(t.events.map { $0.0 } == [.onset])
                    let latency = (t.events.first?.1 ?? .infinity) - landing
                    #expect((0.10...0.25).contains(latency))
                    #expect(t.s.happiness == 0 && t.s.bouts == 0 && t.s.stage == .calm)
                }
            }
        }
    }

    @Test func theRecognizedGestureCanBeObservedWithoutConfusingItWithAHapticRequest() {
        var t = Trial()
        var recognized: [HeadPettingFeedback] = []
        var requested: [HeadPettingFeedback] = []
        for i in 0..<48 {
            t.sample(0.4 + 0.0029 * Double(i), allows: i > 32)
            if let event = t.s.lastFeedbackOpportunity {
                #expect(t.s.hasActiveContact && t.s.stage == .calm)
                recognized.append(event)
            }
            if let event = t.s.lastFeedbackEvent { requested.append(event) }
        }
        #expect(recognized == [.onset] && requested.isEmpty)
        t.lift()
        #expect(t.s.lastFeedbackOpportunity == nil && !t.s.hasActiveContact)
        for i in 0..<48 {
            t.sample(0.4 + 0.0029 * Double(i))
            if let event = t.s.lastFeedbackOpportunity { recognized.append(event) }
            if let event = t.s.lastFeedbackEvent { requested.append(event) }
        }
        #expect(recognized == [.onset, .onset] && requested == [.onset])
        t.s.reset(at: t.time)
        #expect(t.s.lastFeedbackOpportunity == nil && t.s.lastFeedbackEvent == nil)
    }

    @Test func firstContactOwnershipAndAFrameOnlyHeadExitRequireANewPhysicalLift() {
        var t = Trial()
        t.sample(0.4, hit: nil) // The user moved the pointer to the face without lifting the first finger.
        t.rub(0.75)
        #expect(!t.s.hasActiveContact && t.requests == 0)
        t.lift()
        t.sample(0.4)
        #expect(t.s.hasActiveContact)
        for i in 1...3 { t.sample(0.4 + 0.004 * Double(i)) }
        t.s.cancel(at: t.time + 0.001) // render tick now sees the pointer just outside, without a new raw sample
        t.rub(0.9)
        #expect(t.requests == 0 && !t.s.hasActiveContact && t.s.lastFeedbackOpportunity == nil)
        t.lift()
        t.rub(0.5)
        #expect(t.events.map { $0.0 } == [.onset] && t.s.hasActiveContact)
    }

    @Test func neitherAClickANoisyFingerANormalSystemGestureNorAPendingFragmentCanPulse() {
        var t = Trial()
        for _ in 0..<20 { t.sample(0.5); t.lift() } // repeated taps / mouse-like landing alone
        for i in 0..<120 { t.sample(0.5 + (i.isMultiple(of: 2) ? 0.0035 : -0.0035)) }
        t.lift(.cancelled)
        t.rub(0.6) // cancelled multi-finger sequence may continue sending positions
        t.lift()
        t.rub(0.6, hit: nil) // button down, drag, wrong hit or route
        t.lift()
        t.sample(0.5)
        for i in 1...4 { t.sample(0.5 + Double(i) * 0.003) }
        t.time += 0.31
        t.rub(0.65) // gap after plausible beginning does not complete it
        t.lift()
        #expect(t.requests == 0 && t.s.happiness == 0)
        t.rub(0.6)
        #expect(t.events.map { $0.0 } == [.onset])
    }

    @Test func aSharedBellyGateDropsOnsetAndOnlyAGenuineLaterMilestoneCanSignal() {
        var t = Trial()
        let start = t.time
        // Simulate a recent belly request. Reopening the shared gate 700 ms later must not
        // deliver the already consumed onset. This directional path never earns mood credit.
        for i in 0..<75 {
            t.sample(0.5 + Double(i) * 0.0025, allows: t.time - start >= 0.7)
        }
        #expect(t.requests == 0 && t.s.happiness == 0)
        t.lift()
        t.rub(2.1)
        t.rub(1.42, allows: false) // pleased reached in this contact, but gated
        #expect(t.s.stage == .pleased && t.s.qualifyingBouts == 1)
        let prior = t.requests
        t.rub(0.35) // reopening cannot replay that missed transition
        #expect(t.requests == prior && t.events.map { $0.0 } == [.onset])
        t.lift()
        // Isolate the new onset from the later rewarded turn. Neither waiting
        // nor this one-way lead-in can replay the earlier gated milestone.
        let priorScore = t.s.qualifyingSeconds
        for i in 0..<60 {t.sample(0.47 + Double(i)*0.00065)}
        #expect(t.s.qualifyingSeconds == priorScore)
        t.rub(3.1)
        #expect(t.events.map { $0.0 } == [.onset, .onset, .stage(.delighted)])
    }

    @Test func resettingClearsPendingOnsetButRetainsTheLastRequestBudget() {
        var t = Trial()
        t.rub(0.19)
        #expect(t.events.map { $0.0 } == [.onset])
        t.s.reset(at: t.time)
        #expect(t.s.lastFeedbackEvent == nil)
        t.rub(1.4)
        #expect(t.requests == 1) // early fresh contact fell inside the original refractory period
        t.lift()
        t.rub(0.5)
        #expect(t.events.map { $0.0 } == [.onset, .onset])
    }

    @Test func easterEggIsTemporaryAndCannotBeFarmedByResetOrByWaitingOutACooldown() {
        var t = Trial()
        t.rub(3.4); t.lift()
        let start = t.time
        while !t.s.isCelebrating && t.time - start < 12 {
            t.sample(0.5 + 0.058 * sin((t.time - start) * 2 * .pi / 0.92))
        }
        #expect(t.s.isCelebrating && t.s.stage == .delighted)
        t.lift()
        let egg = t.time
        let pose = t.s.advance(at: egg + 0.2)
        #expect(abs(pose.lean) > 0.10 && pose.bellyCompression == 0 && pose.breathing == 0)
        t.s.reset(at: egg + 0.3)
        t.time = egg + 0.3
        #expect(!t.s.isCelebrating && t.s.stage == .calm && t.s.advance(at: t.time) == .rest)
        for _ in 0..<3 { t.rub(5.4); t.lift() }
        #expect(t.s.stage == .delighted && !t.s.isCelebrating)
        t.time = egg + 46
        _ = t.s.advance(at: t.time)
        #expect(!t.s.isCelebrating)
        t.time += 55
        _ = t.s.advance(at: t.time)
        #expect(t.s.stage == .calm && t.s.bouts == 0)
        t.rub(3.4); t.lift()
        let again = t.time
        while !t.s.isCelebrating && t.time - again < 8 {
            t.sample(0.5 + 0.058 * sin((t.time - again) * 2 * .pi / 0.92))
        }
        #expect(t.s.isCelebrating) // fresh valid threshold crossing, not a deferred wakeup
    }

    @Test func staleAndDuplicateSamplesCannotAdvanceOrRestartAStoppedSession() {
        var t = Trial()
        t.rub(2)
        let old = t.s.happiness
        let touch = TouchContact(identity: 7, x: 0.9, y: 0.1)!
        for bogus in [t.time, t.time - 1, .nan] {
            let accepted = t.s.consume(
                TouchSnapshot(uptime: bogus, contact: touch), headHit: 0.5, allowsFeedback: true)
            #expect(!accepted && t.s.happiness == old)
        }
        t.s.reset(at: t.time + 1)
        let late = t.s.consume(
            TouchSnapshot(uptime: t.time + 0.2, contact: touch), headHit: 0.5, allowsFeedback: true)
        #expect(!late && t.s.stage == .calm && !t.s.hasActiveContact)
        let pose = t.s.advance(at: t.time + 20)
        #expect(pose == .rest && !t.s.isCelebrating && t.s.happiness == 0)
    }
}
