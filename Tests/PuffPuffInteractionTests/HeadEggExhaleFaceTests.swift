import Testing
@testable import PuffPuffInteraction

struct HeadEggExhaleFaceTests {
    let live = PetPose(lean:-0.41,gaze:0.72,finDeflection:0.38,eyelidClosure:0.19,
                       bellyCompression:0.41,attention:0.52,breathing:0.38,cheekPuff:0.17)

    @Test func smileIsVisualOnlyAndPreservesLiveBody() {
        for base in [PetPose.rest,live] {
            for t in [-1.0,0,0.17,0.51,0.90,HeadRhythmTimeline.visualDuration,9,.nan] {
                #expect(HeadEggExhaleFace.pose(base:base,elapsed:t) == base)
            }
            var prev = base
            for i in 0...2820 {
                let p=HeadEggExhaleFace.pose(base:base,elapsed:Double(i)/1000)
                #expect(p.lean == base.lean && p.finDeflection == base.finDeflection)
                #expect(p.bellyCompression == base.bellyCompression && p.breathing == base.breathing && p.attention == base.attention)
                #expect(abs(p.cheekPuff-prev.cheekPuff)<0.005 && abs(p.eyelidClosure-prev.eyelidClosure)<0.005)
                prev=p
            }
            let held=HeadEggExhaleFace.pose(base:base,elapsed:1.75)
            let breath=HeadEggExhaleFace.pose(base:base,elapsed:2.25)
            #expect(held.cheekPuff > 0.60 && held.eyelidClosure > 0.60)
            #expect(held.cheekPuff - breath.cheekPuff > 0.25 && held.eyelidClosure - breath.eyelidClosure > 0.09)
            #expect(prev == base)
        }
        let blink=PetPose(eyelidClosure:0.96)
        #expect(HeadEggExhaleFace.pose(base:blink,elapsed:1.02).eyelidClosure == 0.96)
    }
}
