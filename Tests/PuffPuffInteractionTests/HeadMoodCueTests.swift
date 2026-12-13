import Testing
@testable import PuffPuffInteraction

struct HeadMoodCueTests {
    private let base=PetPose(lean:0.27,gaze:-0.21,finDeflection:0.11,eyelidClosure:0.06,
                             bellyCompression:0.16,attention:0.45,breathing:0.15,cheekPuff:0.04)
    @Test func returnStrokesGiveReadableFinThenCheekSmile() {
        #expect(HeadMoodCues.affectionate(base:.rest,seconds:3.4) == .rest)
        let early=HeadMoodCues.affectionate(base:base,seconds:0.3)
        let like=HeadMoodCues.affectionate(base:base,seconds:1.5)
        let comfy=HeadMoodCues.affectionate(base:base,seconds:3.25)
        #expect(early == base && like.finDeflection>early.finDeflection+0.25)
        #expect(comfy.cheekPuff>like.cheekPuff+0.30 && comfy.eyelidClosure>like.eyelidClosure+0.11)
        #expect(comfy.lean==base.lean && comfy.gaze==base.gaze && comfy.bellyCompression==base.bellyCompression)
    }
    @Test func realAwardHasAQuietEyelidAndFinEnvelopeOnlyAfterEachFullFilm() {
        for variant in [HeadEggVariant.backflip,.exhale] {
            let deadline=HeadPettingSession.eggCooldownSeconds
            func pose(_ visualAge:Double)->PetPose {
                HeadMoodCues.resting(base:base,remaining:deadline-variant.visualDuration-visualAge,variant:variant)
            }
            #expect(pose(-0.01)==base && pose(0)==base)
            #expect(pose(0.005).eyelidClosure-base.eyelidClosure < 0.001)
            let first=pose(1.2), middle=pose(24), lifted=pose(44-variant.visualDuration)
            #expect(first.eyelidClosure>0.59 && first.finDeflection < -0.37)
            #expect(middle.eyelidClosure>0.25 && middle.eyelidClosure<0.58 && first.eyelidClosure>middle.eyelidClosure)
            #expect(lifted.eyelidClosure<0.11 && abs(lifted.finDeflection-base.finDeflection)<0.05)
            #expect(pose(45-variant.visualDuration)==base)
            for i in 16...800 {let p=pose(Double(i)/24);#expect(p.eyelidClosure<=0.755 && p.gaze==base.gaze && p.lean==base.lean && p.bellyCompression==base.bellyCompression)}
            #expect(abs(pose(1.0).breathing-pose(3.3).breathing)>0.3)
            #expect(pose(1.4).eyelidClosure>pose(3.4).eyelidClosure+0.12)
        }
    }
}
