import Testing
@testable import PuffPuffInteraction

struct HeadEggHappyFaceTests {
    let moving = PetPose(lean: -0.49, gaze: 0.51, finDeflection: -0.37, eyelidClosure: 0.27, bellyCompression: 0.28, attention: 0.12, breathing: 0.77, cheekPuff: 0.06)

    @Test func priorBeatsAndFinalFramePassThroughWithoutRewritingOtherMotion() {
        for base in [PetPose.rest, moving] {
            for t in [-Double.infinity, -1.0, 0, 0.17, 0.51, 0.88, 0.92, HeadRhythmTimeline.visualDuration, 3.0, Double.nan] {
                #expect(HeadEggHappyFace.pose(base: base, elapsed: t) == base)
            }
            for i in 0...300 {
                let p = HeadEggHappyFace.pose(base: base, elapsed: Double(i)/100)
                #expect(p.breathing == base.breathing && p.bellyCompression == base.bellyCompression)
                #expect((0...1).contains(p.eyelidClosure) && (0...1).contains(p.cheekPuff))
            }
        }
    }

    @Test func fullHoldKeepsRoundCheeksAndAReadableChangingSmile() {
        for base in [PetPose.rest, moving] {
            let entry = HeadEggHappyFace.pose(base: base, elapsed: 1.24)
            let middle = HeadEggHappyFace.pose(base: base, elapsed: 1.76)
            let finish = HeadEggHappyFace.pose(base: base, elapsed: 2.10)
            for p in [entry, middle, finish] {
                #expect(p.cheekPuff >= 0.75 && p.eyelidClosure >= 0.60)
                #expect(p.eyelidClosure < 0.80 && p.finDeflection > 0.07)
            }
            #expect(middle.eyelidClosure-entry.eyelidClosure > 0.145)
            #expect(middle.finDeflection-finish.finDeflection > 0.18)
            #expect(middle.cheekPuff-finish.cheekPuff > 0.11)
            var prev = base
            for i in 0...2840 {
                let p = HeadEggHappyFace.pose(base: base, elapsed: Double(i)/1000)
                #expect(abs(p.eyelidClosure-prev.eyelidClosure) < 0.005 && abs(p.cheekPuff-prev.cheekPuff) < 0.005)
                prev = p
            }
            #expect(prev == base)
        }
        let closing = PetPose(eyelidClosure:0.93)
        #expect(HeadEggHappyFace.pose(base:closing,elapsed:1.02).eyelidClosure == 0.93)
    }
}
