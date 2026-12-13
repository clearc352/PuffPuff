import Testing
import simd
@testable import PuffPuffInteraction

@Suite struct NoseTeaseTests {
    typealias P = SIMD2<Double>
    private struct Trace {
        var session = NoseTeaseSession()
        let width: Double
        let sign: Double
        let origin = P(578, -242) // global screen points; origin intentionally not zero
        init(width: Double = 150, sign: Double = 1) { self.width = width; self.sign = sign }
        @discardableResult mutating func step(_ t: Double, _ x: Double, hit: Bool = false,
                                              available: Bool = true, movingNose: Double = 0) -> NoseTeaseFrame {
            session.step(at: t, pointer: origin + P(x * sign * width, 0),
                         snout: origin + P(movingNose * sign * width, 0), modelWidth: width,
                         onSnout: hit, available: available)
        }
        mutating func throughDwell(_ t: Double = 0) {
            step(t, 0.21); step(t+0.08, 0.125); step(t+0.16, 0.013, hit: true)
            step(t+0.24, 0.014, hit: true); step(t+0.34, 0.012, hit: true)
            step(t+0.43, 0.013, hit: true)
        }
        @discardableResult mutating func trigger(_ t: Double = 0) -> NoseTeaseFrame {
            throughDwell(t)
            step(t+0.52, 0.104); step(t+0.58, 0.122)
            return step(t+0.67, 0.017, hit: true)
        }
    }

    @Test func visibleLipNotDragBridgeBellyOrEyes() {
        #expect(NoseTeasePatch.contains(NoseTeasePatch.anchor))
        #expect(NoseTeasePatch.contains([0.420, -0.035, -0.038]))
        #expect(!NoseTeasePatch.contains([0.43, 0.05, 0.004])) // native nose bridge
        #expect(!NoseTeasePatch.contains([0.42, -0.035, 0.148])) // cheek/eye side
        #expect(!NoseTeasePatch.contains([0.25, -0.07, 0]))
    }

    @Test func allFourSizesWorkFromEitherSideAndPreserveChoreography() {
        for width in [60.0, 90.0, 120.0, 150.0] {
            var left = Trace(width: width, sign: -1), right = Trace(width: width, sign: 1)
            #expect(left.trigger().didTrigger); #expect(right.trigger().didTrigger)
            for t in [0.79, 0.99, 1.09, 1.30, 1.53, 1.75, 1.86, 2.05] {
                let a = left.step(t, 0), b = right.step(t, 0)
                #expect(a.active && !a.didTrigger && b.active && !b.didTrigger)
                #expect(abs(a.lateral + b.lateral) < 1e-9 && abs(a.tilt + b.tilt) < 1e-9)
                #expect(a.lift == b.lift && a.pout == b.pout && a.finFold == b.finFold)
                if t == 0.79 { #expect(b.finFold > 0.5 && b.lateral < 0 && b.pout == 0) }
                if t == 0.99 { #expect(b.lateral > 0.045 && b.pout > 0.5) }
                if t == 1.09 { #expect(b.lateral > 0.15 && b.opening > 0.85 && b.pitch < 0) }
                if t == 1.30 { #expect(b.finFold < -0.8 && b.tilt > 0 && b.pitch > 0) }
                if t == 1.53 { #expect(b.lateral < -0.01) }
                if t == 1.75 { #expect(b.pout >= 0.5 && b.look.x < -0.35) }
                if t == 1.86 { #expect(b.lid > 0.85) }
            }
            #expect(left.step(2.24, 0) == .neutral)
        }
    }

    @Test func shapeFaceAndEyesSettleWithoutResidualsOrOneFramePop() {
        var t=Trace();let start=t.trigger()
        #expect(start.body(over:.neutral) == .neutral && start.face(over:.rest) == .rest)
        var prev=start, lift=0.0, maxOpen=0.0, maxFins=0.0
        for i in 1...97 {
            let f=t.step(0.67+Double(i)/60,0)
            #expect(abs(f.lateral-prev.lateral)<0.023 && abs(f.tilt-prev.tilt)<0.04)
            #expect(abs(f.finFold-prev.finFold)<0.15 && abs(f.lid-prev.lid)<0.31)
            #expect(abs(f.body(over:.neutral).axes.y-prev.body(over:.neutral).axes.y)<0.035)
            #expect(f.face(over:.rest).bellyCompression==0)
            #expect(f.opening>=0 && f.opening<=1 && f.lid>=0 && f.lid<=1)
            lift=max(lift,f.lift);maxOpen=max(maxOpen,f.opening);maxFins=max(maxFins,abs(f.finFold));prev=f
        }
        #expect(lift>0.048 && maxOpen>0.9 && maxFins>0.85)
        #expect(prev == .neutral && prev.body(over:.neutral) == .neutral && prev.face(over:.rest) == .rest)
    }

    @Test func blockedAttemptCannotResumeMidGesture() {
        var a = Trace()
        a.throughDwell()
        a.step(0.55, 0.13)
        #expect(a.step(0.60, 0.12, available: false) == .neutral)
        #expect(a.step(0.68, 0.012, hit: true) == .neutral)
        #expect(a.trigger(0.85).didTrigger)
        // Competing owner immediately cancels visuals. It cannot clear the 7.5 s play pause.
        #expect(a.step(1.59, 0, available: false) == .neutral)
        #expect(a.trigger(1.75) == .neutral)
    }

    @Test func holdOnePassAndTooBriefReturnNeverTrigger() {
        var a = Trace()
        for i in 0..<100 { #expect(a.step(Double(i)/30, 0, hit: true) == .neutral) }
        var b = Trace()
        for (i,x) in [0.19, 0.09, 0.016, -0.02, -0.09, -0.18, -0.26].enumerated() {
            #expect(b.step(Double(i)/20, x, hit: abs(x)<0.04) == .neutral)
        }
        var c = Trace()
        c.step(0, 0.18); c.step(0.08, 0.01, hit: true)
        c.step(0.19, 0.12)
        #expect(c.step(0.26, 0.015, hit: true) == .neutral)
    }

    @Test func movingFishCannotSupplyAnyOfTheThreePointerLegs() {
        var a = Trace()
        a.step(0, 0.18); a.step(0.1, 0.18, hit: true, movingNose: 0.18)
        a.step(0.3, 0.18, hit: true, movingNose: 0.18); a.step(0.4, 0.18, hit: true, movingNose: 0.18)
        a.step(0.48, 0.31, movingNose: 0.18)
        #expect(a.step(0.58, 0.18, hit: true, movingNose: 0.18) == .neutral)
        var b = Trace()
        b.throughDwell(); b.step(0.55, 0.013, movingNose: -0.14)
        #expect(b.step(0.65, 0.013, hit: true) == .neutral)
        var c = Trace()
        c.throughDwell(); c.step(0.55, 0.13)
        #expect(c.step(0.65, 0.13, hit: true, movingNose: 0.13) == .neutral)
    }

    @Test func sevenAndAHalfSecondPauseAndFreshApproach() {
        var a = Trace()
        #expect(a.trigger().didTrigger)
        for i in 1...57 { #expect(!a.step(0.67+Double(i)*0.1, 0, hit: true).didTrigger) }
        #expect(!a.trigger(6.4).didTrigger)
        for i in 0...10 { #expect(!a.step(7.12+Double(i)*0.1, 0, hit: true).didTrigger) }
        #expect(a.trigger(8.2).didTrigger)
    }

    @Test func staleOrShrinkingGeometryCannotCompletePartialGesture() {
        var a = Trace()
        a.throughDwell(); a.step(0.5, 0.12)
        #expect(a.step(2.0, 0.013, hit: true) == .neutral)
        var b = Trace()
        b.throughDwell(); b.step(0.5, 0.12)
        #expect(b.session.step(at: 0.6, pointer: b.origin, snout: b.origin, modelWidth: 60,
                               onSnout: true, available: true) == .neutral)
    }
}
