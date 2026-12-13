import Foundation
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

struct PettingPriorityTests {
    private let screen = CGRect(x: 0, y: 0, width: 960, height: 540)
    private let patch = SIMD3<Float>(0.2, -0.22, 0.13)

    private func sample(_ i: Int, finger: Int = 1) -> TouchSnapshot {
        let t = Double(i) / 60
        return TouchSnapshot(uptime: t, contact: .init(identity: finger, x: 0.5 + 0.03 * sin(t * 8), y: 0.5))
    }

    @Test func takesTheCurrentTransformNotTheNextActionFrame() {
        for action in [DesktopMotion.Activity.swim, .turn, .peek] {
            let early = 1.0...1, far = 300.0...300
            let timing = DesktopMotion.Timing(peekWait: action == .peek ? early : far,
                swimWait: action == .swim ? early : far, turnWait: action == .turn ? early : far)
            for frame in [59, 78] {
                var s = IdleSigh(seed: 12)
                var m = DesktopMotion(origin: .zero, limits: screen, at: 0, timing: timing, seed: 42)
                for i in 0...frame { m.advance(at: Double(i)/60, contactPose: nil) }
                #expect(m.activity == (frame == 59 ? .idle : action))
                let entry = m.appearance
                m.beginPetting(at: Double(frame + 1)/60, sigh: &s)
                var stable = true, breaths = Set<Double>(), fins = Set<Double>(), lids = Set<Double>()
                for i in frame+1...1500 {
                    m.advance(at: Double(i)/60, contactPose: nil, petting: true)
                    let shown = m.appearance
                    stable = stable && m.activity == .contact && shown.origin == entry.origin
                        && shown.hoverX == entry.hoverX && shown.displayHeading == entry.displayHeading
                        && shown.idleBody == entry.idleBody && shown.pose.lean == entry.pose.lean
                    breaths.insert(shown.pose.breathing)
                    fins.insert(shown.pose.finDeflection)
                    lids.insert(shown.pose.eyelidClosure)
                }
                #expect(stable)
                #expect(breaths.count > 30 && fins.count > 30 && lids.count > 2)
            }
        }
    }

    @Test func longContactDoesNotQueueMissedActionsOrRestartLaunchScout() {
        var m = DesktopMotion(origin: .zero, limits: screen, at: 0, seed: 23)
        var s = IdleSigh(seed: 7)
        m.beginPetting(at: 0, sigh: &s)
        for i in 0...5400 { m.advance(at: Double(i)/60, contactPose: nil, petting: true) }
        var first: Double?
        for i in 5401...8400 {
            m.advance(at: Double(i)/60, contactPose: nil)
            if m.activity != .idle && m.activity != .settle {
                first = Double(i)/60
                break
            }
        }
        // Settlement + 5...8 quiet + the normal 9...24 look or 12...28 patrol.
        #expect(first.map { (104...123).contains($0) } == true)
    }

    @Test func futureDeadlinesSurviveBriefPetting() {
        let timing = DesktopMotion.Timing(peekWait: 19...19, swimWait: 80...80, turnWait: 110...110)
        var m = DesktopMotion(origin: .zero, limits: screen, at: 0, timing: timing, seed: 23)
        var s = IdleSigh(seed: 7)
        for i in 0...1140 {
            if i == 360 { m.beginPetting(at: 6, sigh: &s) }
            m.advance(at: Double(i)/60, contactPose: nil, petting: (360..<420).contains(i))
        }
        #expect(m.activity == .peek)
    }

    @Test func sighHandsOffOnePublishedShapeWhileTheFaceFades() {
        var m = DesktopMotion(origin: .zero, limits: screen, at: 0, seed: 88)
        var s = IdleSigh(seed: 7)
        _ = s.sample(at: 0, activity: .idle, free: true)
        _ = s.sample(at: 0.1, activity: .turn, free: true)
        _ = s.sample(at: 0.2, activity: .idle, free: true)
        _ = s.sample(at: 0.5, activity: .idle, free: true)
        _ = s.sample(at: 0.8, activity: .idle, free: true)
        let frame = s.sample(at: 1.1, activity: .idle, free: true)
        let shape = frame.body(over: m.appearance.idleBody)
        #expect(shape != .neutral)
        m.beginPetting(at: 1.101, sigh: &s)
        for i in 0...60 {
            let t = 1.101 + Double(i)/60
            m.advance(at:t, contactPose:nil, petting:true)
            let overlay = s.sample(at:t, activity:m.activity, free:false)
            #expect(overlay.body(over: m.appearance.idleBody) == shape)
        }
        #expect(!s.isPlaying)
    }

    @Test func headSelectsAndCoolsOnceBeforeOrdinaryLift() throws {
        for variant in [HeadEggVariant.exhale, .backflip] {
            var draws = 0
            var h = HeadPettingSession(crescendo: true, revealOnLift: true, selectEgg: { draws += 1; return variant })
            for i in 0...313 {
                _ = h.consume(sample(i), headHit: 0.1, allowsFeedback: true)
                _ = h.advance(at: sample(i).uptime)
            }
            let earned = try #require(h.celebrationBeganAt)
            #expect(h.hasActiveContact && h.presentation.pending && h.presentation.beganAt == nil)
            #expect(draws == 1 && h.celebrationVariant == variant && h.celebrationGeneration == 1)
            #expect(h.qualifyingSeconds == 4.5)
            #expect(abs(h.celebrationCooldownRemaining(at: earned)-45) < 1e-8)
            let release = sample(314).uptime
            let request = h.consume(.init(uptime:release, end:.released), headHit: nil,
                                    allowsFeedback: true, verifiedLift: true)
            #expect(!request && !h.hasActiveContact && !h.presentation.pending)
            #expect(h.presentation.beganAt == release)
            _ = h.consume(.init(uptime:release+0.1, end:.released), headHit:nil, allowsFeedback:true, verifiedLift:true)
            #expect(h.presentation.beganAt == release && draws == 1)
            #expect(h.celebrationCooldownRemaining(at: earned+45) == 0)
        }
    }

    @Test func continuousHeadContactOutlivesEitherMovieButPresentsOnceAtLift() throws {
        for variant in [HeadEggVariant.exhale, .backflip] {
            for fps in [30, 60, 120] {
                for delay in [variant.visualDuration, 5.0, 46.0] {
                    var draws = 0
                    var h = HeadPettingSession(crescendo: true, revealOnLift: true, selectEgg: { draws += 1; return variant })
                    var index = 0
                    func move(_ t: Double) {
                        let x = 0.5 + 0.03 * sin(t * 8)
                        _ = h.consume(.init(uptime:t,contact:.init(identity:1,x:x,y:0.5)),headHit:0,allowsFeedback:true)
                        _ = h.advance(at:t)
                    }
                    while h.celebrationBeganAt == nil && index < 9 * fps {
                        move(Double(index)/Double(fps)); index += 1
                    }
                    let earned = try #require(h.celebrationBeganAt)
                    let release = earned + delay
                    while Double(index)/Double(fps) < release - 1e-8 {
                        move(Double(index)/Double(fps)); index += 1
                    }
                    #expect(h.hasActiveContact && h.presentation.pending && h.presentation.beganAt == nil)
                    #expect(h.celebrationVariant == variant && h.celebrationGeneration == 1 && draws == 1)
                    #expect(abs(h.celebrationCooldownRemaining(at:release) - max(0,45-delay)) < 1e-8)
                    let beat = h.consume(.init(uptime:release,end:.released),headHit:nil,allowsFeedback:true,verifiedLift:true)
                    #expect(!beat && !h.presentation.pending && h.presentation.beganAt == release)
                    _ = h.consume(.init(uptime:release+0.01,end:.released),headHit:nil,allowsFeedback:true,verifiedLift:true)
                    #expect(h.presentation.beganAt == release && h.celebrationGeneration == 1)
                    #expect(h.celebrationCooldownRemaining(at:earned+45) == 0)
                }
            }
        }
    }

    @Test func parkedPendingContactNeverBanksAnotherSelectionWhenMotionResumes() throws {
        var draws = 0
        var h = HeadPettingSession(crescendo:true,revealOnLift:true,selectEgg: {
            draws += 1
            return draws == 1 ? .backflip : .exhale
        })
        for i in 0...3700 {
            let t = Double(i)/60
            let x = (300..<3300).contains(i) ? 0.5 : 0.5 + 0.03 * sin(t * 8)
            _ = h.consume(.init(uptime:t,contact:.init(identity:1,x:x,y:0.5)),headHit:0,allowsFeedback:true)
            _ = h.advance(at:t)
        }
        let release = 3701.0/60
        #expect(h.celebrationCooldownRemaining(at:release) == 0 && h.presentation.pending)
        #expect(h.celebrationGeneration == 1 && draws == 1 && h.celebrationVariant == .backflip)
        _ = h.consume(.init(uptime:release,end:.released),headHit:nil,allowsFeedback:true,verifiedLift:true)
        #expect(h.presentation.beganAt == release)
    }

    @Test func rejectedReplacedAndStaleHeadShowsNeverReplay() throws {
        for reason in ["cancel", "cross", "covered", "gap", "unverified", "reset"] {
            var h = HeadPettingSession(crescendo:true, revealOnLift:true, selectEgg:{ .backflip })
            for i in 0...288 { _ = h.consume(sample(i),headHit:0,allowsFeedback:false) }
            let earned = try #require(h.celebrationBeganAt)
            #expect(h.presentation.pending)
            switch reason {
            case "cancel": _ = h.consume(.init(uptime:4.81,end:.cancelled),headHit:nil,allowsFeedback:false)
            case "cross": _ = h.consume(sample(289,finger:2),headHit:0,allowsFeedback:false)
            case "covered": h.cancel(at:4.81)
            case "gap": _ = h.advance(at: 6.29)
            case "unverified":
                for i in 289...378 { _ = h.consume(sample(i),headHit:0,allowsFeedback:false) }
                _ = h.consume(.init(uptime:6.305,end:.released),headHit:nil,allowsFeedback:true,verifiedLift:false)
            default: h.reset(at:4.81)
            }
            _ = h.consume(.init(uptime:6.31,end:.released),headHit:nil,allowsFeedback:true,verifiedLift:true)
            #expect(!h.presentation.pending && h.presentation.beganAt == nil)
            #expect(h.celebrationCooldownRemaining(at:earned+10) > 34.99)
        }
    }

    @Test func bellyKeepsTheThirdWaveThenPerformsOnlyOnFreshLift() throws {
        for reason in ["release","cancel","invalid","newFinger","timeout","late","depart"] {
            var b = BellyTickleSession(revealOnLift: true)
            var count = 0
            for i in 0...231 {
                if b.consume(sample(i),verifiedRaw:true,surface:patch) { count += 1 }
            }
            let earned = try #require(b.awardTime)
            let held = b.frame(at:3.85)
            #expect(count == 1 && b.presentation.pending && !held.isRevealing)
            #expect(held.anchor == patch && held.anchorWeight == 1 && abs(held.roll)<0.6)
            #expect(b.seconds >= 3.2 && b.turns >= 2)
            var lift = 3.86
            switch reason {
            case "cancel": b.consume(.init(uptime:3.855,end:.cancelled),verifiedRaw:false)
            case "newFinger": b.consume(sample(232,finger:2),verifiedRaw:true,surface:patch); lift=3.88
            case "timeout": lift=4.25
            case "late":
                for i in 232...435 { b.consume(sample(i),verifiedRaw:true,surface:patch) }
                lift=7.26
            case "depart": b.leaveVisiblePatch(at:3.852)
            default: break
            }
            b.consume(.init(uptime:lift,end:.released),verifiedRaw:reason != "invalid")
            b.consume(.init(uptime:lift+0.01,end:.released),verifiedRaw:true)
            #expect(!b.presentation.pending && b.awardTime == earned)
            #expect(b.presentation.beganAt == (reason == "release" ? lift : nil))
            #expect(b.frame(at:lift+1.1).isRevealing == (reason == "release"))
            #expect(b.cooling(at:earned + 29.999) && !b.cooling(at:earned + 30.001))
        }
    }

    @Test func edgeRebaseIsNotMotionOrTimeCredit() {
        var b = BellyTickleSession(revealOnLift:true)
        var h = HeadPettingSession(crescendo:true,revealOnLift:true)
        for i in 0...110 {
            b.consume(sample(i),verifiedRaw:true,surface:patch)
            _ = h.consume(sample(i),headHit:0,allowsFeedback:true)
        }
        let score = h.qualifyingSeconds, belly = b.seconds, turns = b.turns
        for i in 111...130 {
            let request = h.consume(sample(i),headHit:nil,allowsFeedback:true,pauseAtEdge:true)
            #expect(!request && h.hasActiveContact)
        }
        b.rebase(sample(120).contact!,at:2)
        _ = b.consume(sample(120),verifiedRaw:true,surface:patch)
        _ = h.consume(sample(131),headHit:0,allowsFeedback:true)
        #expect(score == h.qualifyingSeconds && h.hasActiveContact)
        #expect(b.seconds == belly && b.turns == turns)
        #expect(RubBubbleCue.earnedHeart(.edgeGrace)?.kind == .edge)
        #expect(RubBubbleCue.earnedHeart(.active)?.ticks == 36)
    }
}
