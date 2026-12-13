import Testing
@testable import PuffPuffInteraction

struct HeadPettingExpressionTests {
    private func sample(_ seconds: Double, _ stage: HeadPettingStage,
                        toward: Double = 0.6, warmth: Double = 1, accent: Double = .infinity,
                        time: Double = 0) -> PetPose {
        HeadPettingExpression.pose(seconds: seconds, stage: stage, toward: toward, warmth: warmth,
                                   time: time, accentAge: accent)
    }

    @Test func progressesFromAttentionToContentmentWithoutCompressingTheBellyOrInflating() {
        let first = sample(0, .calm), interested = sample(1.7, .curious)
        let liking = sample(3.2, .pleased), content = sample(HeadPettingSession.eggQualifyingSeconds, .delighted)
        #expect(first.earliestFaceAmplitude < 0.055)
        #expect(interested.gaze > first.gaze + 0.20 && interested.eyelidClosure < liking.eyelidClosure)
        #expect(liking.eyelidClosure > 0.42 && content.eyelidClosure > liking.eyelidClosure + 0.15)
        #expect(content.lean > interested.lean && content.gaze > interested.gaze)
        #expect(interested.cheekPuff > 0.10 && first.cheekPuff == 0 && liking.cheekPuff == 0 && content.cheekPuff == 0)
        for p in [first, interested, liking, content] {
            #expect(p.bellyCompression == 0 && p.breathing == 0 )
        }
    }

    @Test func onBeatFinStrokeIsLargerLaterButTheUnaccentedBaseIsSlowAndBounded() {
        let quietStart = sample(0.2, .calm), beatStart = sample(0.2, .calm, accent: 0.064)
        let quietEnd = sample(HeadPettingSession.eggQualifyingSeconds, .delighted), beatEnd = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, accent: 0.064)
        #expect(beatStart.finDeflection - quietStart.finDeflection < 0.060)
        #expect(beatEnd.finDeflection - quietEnd.finDeflection > 0.71)
        #expect(beatEnd.eyelidClosure > quietEnd.eyelidClosure)
        #expect(sample(HeadPettingSession.eggQualifyingSeconds, .delighted, accent: 0.41) == quietEnd)
        #expect(sample(HeadPettingSession.eggQualifyingSeconds, .delighted, accent: 0.30).finDeflection < quietEnd.finDeflection - 0.19)
        let centerHigh = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, toward: 0, time: 0.525)
        let centerLow = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, toward: 0, time: 1.575)
        #expect(centerHigh.lean - centerLow.lean > 0.46)
        for i in 0...200 {
            let p = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, toward: 1, accent: 0.064, time: Double(i)/100)
            #expect(abs(p.lean) <= 0.96 && abs(p.finDeflection) <= 1)
            #expect(p.eyelidClosure < 0.80 && p.eyelidClosure > 0.73)
            let q = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, warmth: 0, accent: 0.064, time: Double(i)/100)
            #expect(q == .rest)
        }
        #expect(sample(.nan, .pleased) == .rest)
    }

    @Test func ordinaryMilestonesDoNotStepAndTheFinalFinComesHomeToTheCurrentExpression() {
        let stages: [(Double, HeadPettingStage, HeadPettingStage)] = [(1.1, .calm, .curious), (3.0, .curious, .pleased)]
        for (boundary, old, new) in stages {
            let p = sample(boundary - 0.001, old)
            let q = sample(boundary + 0.001, new)
            #expect(abs(p.eyelidClosure - q.eyelidClosure) < 0.002 &&
                    abs(p.lean - q.lean) < 0.002)
        }
        let goal = sample(HeadPettingSession.eggQualifyingSeconds, .delighted, warmth: 0.7)
        #expect(HeadRhythmTimeline.presented(at: HeadRhythmTimeline.duration, toward: 0.6,
                                             from: sample(4.4, .pleased), settlingTo: goal) == goal)
        // During the whole tactile figure, the eyelids never spring open between the beats.
        for k in 10...90 {
            let p = HeadRhythmTimeline.presented(at: Double(k)/100, toward: 0.6,
                                                 from: sample(4.4, .pleased), settlingTo: goal)
            #expect(p.eyelidClosure > 0.32)
        }
    }
}

private extension PetPose {
    var earliestFaceAmplitude: Double { max(abs(lean), abs(gaze), abs(finDeflection), eyelidClosure) }
}
