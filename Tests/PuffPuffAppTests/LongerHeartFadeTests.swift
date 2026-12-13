import Foundation
import Testing
@testable import PuffPuffApp
@Suite struct LongerHeartFadeTests {
    @Test func stillPresentAtOldDeadlineAndGoneAtNewDeadline() {
        let c=RubBubbleCue(kind:.rubbing,ticks:12,title:"",detail:"")
        var h=ReleasedHeart();h.record(at:0,point:.zero);h.didShow(c);h.didLift(at:0,arrival:0,visible:c)
        #expect(ReleasedHeart.duration==1.30)
        #expect(h.frame(at:0.76)!.opacity>0.35)
        #expect(h.frame(at:0.76)!.cue.ticks==12)
        #expect(h.frame(at:1.29)!.opacity>0)
        #expect(h.frame(at:1.30)==nil)
    }
}