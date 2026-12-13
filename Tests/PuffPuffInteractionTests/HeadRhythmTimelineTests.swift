import Foundation
import Testing
@testable import PuffPuffInteraction

struct HeadRhythmTimelineTests {
    private static func magnitude(_ a: PetPose, _ b: PetPose) -> Double {
        [abs(a.lean-b.lean), abs(a.gaze-b.gaze), abs(a.finDeflection-b.finDeflection),
         abs(a.eyelidClosure-b.eyelidClosure), abs(a.attention-b.attention)].max()!
    }

    @Test func inflationHoldsAndReturnsWithoutOverlappingTheHapticLandmarks() {
        typealias T = HeadRhythmTimeline
        #expect(T.beatOffsets.allSatisfy { T.inflationScale(at: $0) == 1 })
        #expect(T.inflationScale(at: 0.88) == 1)
        #expect(abs(T.inflationScale(at: 1.28) - 1.18) < 0.00001)
        #expect(T.inflationScale(at: 1.36) == T.inflationScale(at: 1.28))
        for ms in 1220...2120 { #expect(abs(T.inflationScale(at: Double(ms) / 1000) - 1.18) < 0.00000001) }
        #expect(T.inflationScale(at: 2.5) > 1 && T.inflationScale(at: 2.5) < 1.10)
        #expect(T.inflationScale(at: T.visualDuration) == 1)
        #expect(T.inflationScale(at: .nan) == 1)
        var last = 1.0
        for i in 0...2820 {
            let next = T.inflationScale(at: Double(i) / 1000)
            #expect((1...1.18).contains(next) && abs(next - last) < 0.001)
            last = next
        }
    }

    @Test func handThenFinThenBodyHaveNamedVisibleLandmarks() {
        typealias T = HeadRhythmTimeline
        #expect(T.beatOffsets == [0, 0.170, 0.510])
        let p: (Double) -> PetPose = { T.pose(at: $0, toward: 0.8) }
        #expect(p(0) == .rest && p(0.016).lean > 0.12 && p(0.016).gaze > 0.055)
        #expect(p(0.016).finDeflection == 0 && p(0.07).lean > 0.70)
        #expect(p(0.17).finDeflection > 0.99 && p(0.17).lean > 0.49)
        #expect(p(0.51).lean < -0.76 && p(0.51).finDeflection == 0)
        #expect(p(0.51).eyelidClosure >= 0.45 && p(1.032).eyelidClosure > 0.88)
        for step in [1.0 / 120, 1.0 / 60, 1.0 / 30] {
            let atFin = T.Landmark.finApex, atBody = T.Landmark.bodyCatch
            #expect(p(atFin).finDeflection > p(atFin-step).finDeflection && p(atFin).finDeflection > p(atFin+step).finDeflection)
            #expect(p(atBody).lean < p(atBody-step).lean && p(atBody).lean < p(atBody+step).lean)
        }
    }

    @Test func noMouthBellyOrBreathingChannelsAndNoSuddenPoseChanges() {
        var prev = PetPose.rest
        var nLidApex = 0
        var centerPeak = 0.0
        for i in 0...1400 {
            let t = Double(i) / 1000
            let a = HeadRhythmTimeline.pose(at: t, toward: 1)
            let b = HeadRhythmTimeline.pose(at: t, toward: -1)
            #expect(a.bellyCompression == 0 && a.cheekPuff == 0 && a.breathing == 0)
            #expect(a.lean == -b.lean && a.gaze == -b.gaze && a.finDeflection == b.finDeflection)
            #expect(abs(a.lean) <= 0.85 && abs(a.finDeflection) <= 1)
            #expect(Self.magnitude(prev, a) < 0.023)
            if prev.eyelidClosure <= 0.5 && a.eyelidClosure > 0.5 { nLidApex += 1 }
            prev = a
            centerPeak = max(centerPeak, abs(HeadRhythmTimeline.pose(at: t, toward: 0).lean))
        }
        #expect(nLidApex == 1 && centerPeak > 0.53 && prev == .rest)
        #expect(HeadRhythmTimeline.pose(at: -.infinity, toward: 1) == .rest)
        #expect(HeadRhythmTimeline.pose(at: .nan, toward: 1) == .rest)
    }

    @Test func capturedRenderedEntryAndExitDoNotIntroduceLagIntoTheFinOrCatch() {
        let entry = PetPose(lean: -0.32, gaze: -0.38, finDeflection: -0.26, eyelidClosure: 0.42, attention: 0.3)
        let goal = PetPose(lean: 0.12, gaze: 0.20, eyelidClosure: 0.45)
        func frame(_ t: Double) -> PetPose {
            HeadRhythmTimeline.presented(at: t, toward: -0.8, from: entry, settlingTo: goal)
        }
        #expect(frame(0) == entry && Self.magnitude(frame(0.001), entry) < 0.023)
        #expect(frame(0.17) == HeadRhythmTimeline.pose(at: 0.17, toward: -0.8))
        #expect(frame(0.51) == HeadRhythmTimeline.pose(at: 0.51, toward: -0.8))
        #expect(Self.magnitude(frame(1.339), goal) < 0.001 && frame(HeadRhythmTimeline.duration) == goal)
        var last = entry
        for i in 1...1340 {
            let next = frame(Double(i) / 1000)
            #expect(Self.magnitude(next, last) < 0.023); last = next
        }
    }

    private struct Stroke {
        var s = HeadPettingSession(selectEgg: { .exhale })
        var t = 100.0
        var id = 1
        var phase = 0.0
        var last = PetPose.rest
        var haptics = false
        mutating func sample() {
            t += 1/60.0; phase += 1/60.0
            let touch = TouchContact(identity: id, x: 0.5+0.061*sin(phase * 2 * .pi / 0.9), y: 0.5)!
            _ = s.consume(.init(uptime: t, contact: touch), headHit: 0.7, allowsFeedback: haptics)
            last = s.advance(at: t)
        }
        mutating func release() {
            t += 0.013
            _ = s.consume(.init(uptime: t, end: .released), headHit: nil, allowsFeedback: haptics)
            last = s.advance(at: t); phase = 0; id += 1
        }
        mutating func cross() {
            // Purposely enter BOTH pleased and delighted during the last finger:
            // a legacy per-finger haptic stage budget can already be spent.
            for _ in 0..<90 { sample() }; release()
            for _ in 0..<90 { sample() }; release()
            for _ in 0..<1000 { sample(); if s.isCelebrating { break } }
        }
    }

    @Test func genuineCrossingIsSharedWithOrWithoutFeedbackAndSurvivesSpentStageBudget() {
        var a = Stroke(), b = Stroke(); b.haptics = true
        a.cross(); b.cross()
        #expect(a.s.celebrationGeneration == 1 && b.s.celebrationGeneration == 1)
        #expect(a.s.celebrationBeganAt == a.t && a.s.celebrationBeganAt == b.s.celebrationBeganAt)
        #expect(a.s.lastFeedbackEvent == nil && b.s.lastFeedbackEvent == nil)
        #expect(a.s.hasFreshRubMotion(at: a.t) && !a.s.hasFreshRubMotion(at: a.t + 0.101))
        for _ in 0..<85 { a.sample(); b.sample(); #expect(a.last == b.last) }
        #expect(!a.s.isCelebrating && a.s.celebrationBeganAt == nil && a.s.celebrationGeneration == 1)
        a.release(); #expect(!a.s.hasFreshRubMotion(at: a.t))
        a.sample(); #expect(!a.s.hasFreshRubMotion(at: a.t))
        a.s.reset(at: a.t)
        #expect(a.s.celebrationGeneration == 1 && a.s.celebrationBeganAt == nil)
    }

    @Test func interruptionStartsFromTheLastRenderedPoseAndCannotRearmTheSequence() {
        var a = Stroke(); a.cross()
        for _ in 0..<10 { a.sample() }
        let last = a.last
        #expect(last.finDeflection > 0.75)
        a.s.cancel(at: a.t)
        #expect(a.s.celebrationBeganAt == nil && a.s.celebrationGeneration == 1 && !a.s.hasFreshRubMotion(at: a.t))
        #expect(a.s.advance(at: a.t) == last)
        #expect(Self.magnitude(a.s.advance(at: a.t + 0.001), last) < 0.017)
        #expect(a.s.advance(at: a.t + 1.5) == .rest)
        a.t += 1.5; a.release(); a.sample()
        #expect(a.s.celebrationGeneration == 1 && !a.s.isCelebrating)
    }
}
