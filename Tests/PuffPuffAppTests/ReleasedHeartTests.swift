import AppKit
import Testing
@testable import PuffPuffApp

@Suite struct ReleasedHeartTests {
    let cue=RubBubbleCue(kind:.rubbing,ticks:17,title:"",detail:"")
    let center=CGPoint(x:31,y:80)
    @Test func freezesVisualAndEasesToZeroWithoutRefreshing(){
        var r=ReleasedHeart();r.record(at:2,point:center);r.didShow(cue);r.didLift(at:2.02,arrival:2.02,visible:cue)
        #expect(r.frame(at:2.02)?.opacity==1)
        var last:CGFloat=1
        for tick in 1..<130 {
            let f=r.frame(at:2.02+Double(tick)/100);#expect(f?.cue==cue && f?.anchor==center)
            #expect((f?.opacity ?? 1)<last);last=f?.opacity ?? 0
            if tick==65 {#expect(abs(last-0.5)<0.00001)}
        }
        r.didLift(at:3.30,arrival:3.30,visible:cue)
        #expect(r.frame(at:3.33)==nil && !r.isFading)
    }
    @Test func neverStartsWithoutVisibleRecentOwnedPresentation(){
        var r=ReleasedHeart();r.didLift(at:2,arrival:2,visible:cue);#expect(!r.isFading)
        r.record(at:2,point:center);r.didShow(cue);r.didLift(at:2.01,arrival:2.01,visible:nil);#expect(!r.isFading)
        r.record(at:2,point:center);r.didShow(cue);r.didLift(at:2.21,arrival:2.21,visible:cue);#expect(!r.isFading)
        r.record(at:2,point:center);r.didShow(cue);r.didLift(at:2.01,arrival:2.24,visible:cue);#expect(!r.isFading)
        r.record(at:2,point:center);r.didShow(cue);r.didLift(at:2.01,arrival:2.01,visible:cue);r.reset();#expect(r.frame(at:2.02)==nil)
    }
}
