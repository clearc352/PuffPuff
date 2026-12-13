import Testing
@testable import PuffPuffInteraction

struct MinimalMoodExpressionTests {
    private let neutral = PetPose(lean:0.15,gaze:-0.17,finDeflection:0.05,eyelidClosure:0.06,
                                  bellyCompression:0.1,attention:0.45,breathing:0.22,cheekPuff:0.025)

    @Test func welcomeThenComfortHaveDistinctSilhouettesWithoutHud() {
        func pose(_ s:Double)->PetPose {HeadMoodCues.affectionate(base:neutral,seconds:s)}
        let welcome=pose(1.25), comfort=pose(3.6)
        #expect(welcome.finDeflection > 0.42 && comfort.finDeflection < -0.05)
        #expect(comfort.cheekPuff > welcome.cheekPuff+0.40)
        #expect(comfort.eyelidClosure > welcome.eyelidClosure+0.17)
        var previous=pose(0)
        for i in 1...450 {
            let s=Double(i)/100, p=pose(s)
            #expect(abs(p.finDeflection-previous.finDeflection)<0.014)
            #expect(abs(p.cheekPuff-previous.cheekPuff)<0.010)
            #expect(abs(p.eyelidClosure-previous.eyelidClosure)<0.006)
            #expect(p.lean==neutral.lean && p.gaze==neutral.gaze && p.bellyCompression==neutral.bellyCompression)
            previous=p
        }
        #expect(HeadMoodCues.affectionate(base:.rest,seconds:4.49) == .rest)
        #expect(pose(.nan)==neutral)
    }

    @Test func postFilmSmileAndSingleFinStretchResolveExactlyToIdle() {
        for variant in [HeadEggVariant.exhale,.backflip] {
            let start=HeadPettingSession.eggCooldownSeconds-variant.visualDuration
            func p(_ remaining:Double)->PetPose {HeadMoodCues.resting(base:neutral,remaining:remaining,variant:variant)}
            #expect(p(start+0.01)==neutral && p(start)==neutral && p(0)==neutral && p(-0.3)==neutral)
            #expect(p(start-1.2).cheekPuff>p(16).cheekPuff+0.18)
            #expect(p(4.2).finDeflection>p(8.0).finDeflection+0.20)
            #expect(p(4.2).eyelidClosure < p(start-1.2).eyelidClosure-0.2)
            var prior=p(start)
            var remaining=start
            while remaining>0 {
                remaining=max(0,remaining-0.01)
                let next=p(remaining)
                #expect(abs(next.finDeflection-prior.finDeflection)<0.024)
                #expect(abs(next.eyelidClosure-prior.eyelidClosure)<0.022)
                #expect(abs(next.cheekPuff-prior.cheekPuff)<0.013)
                #expect(next.gaze==neutral.gaze && next.lean==neutral.lean)
                prior=next
            }
        }
    }
}
