import Testing
@testable import PuffPuffInteraction

struct HeadEggExhaleBodyTests {
    @Test func landsAfterExistingFigureAndReturnsToCurrentPose() {
        for t in HeadRhythmTimeline.beatOffsets + [0.88,2.82,.nan, .infinity] {
            #expect(HeadEggExhaleBody.frame(at:t) == .neutral)
        }
        let p=PetPose(lean:0.3,gaze:-0.12,finDeflection:0.2,eyelidClosure:0.6,cheekPuff:0.7)
        #expect(HeadEggExhaleBody.frame(at:2.82).pose(base:p) == p)
        let peak=HeadEggExhaleBody.frame(at:1.43)
        let finish=HeadEggExhaleBody.frame(at:2.47)
        #expect(peak.axes.y > 1.035 && peak.axes.z > 1.05 && peak.axes.x < 1)
        #expect(peak.pitch < -0.12 && peak.height > 0.007)
        #expect(peak.pose(base:p).finDeflection > 0.54)
        #expect(finish.pose(base:p).finDeflection < -0.17 && finish.height < -0.008)
        #expect(finish.pose(base:p).eyelidClosure==p.eyelidClosure && finish.pose(base:p).cheekPuff==p.cheekPuff)
    }
    @Test func breathCurvesAreBoundedWithoutSteppedRotationOrPosition() {
        var last=ExhaleBodyFrame.neutral
        for i in 0...2850 {
            let f=HeadEggExhaleBody.frame(at:Double(i)/1000)
            #expect(abs(f.height-last.height)<0.00010 && abs(f.pitch-last.pitch)<0.0009)
            #expect(abs(f.finWeight*f.finTarget-last.finWeight*last.finTarget)<0.005)
            last=f
        }
    }
}
