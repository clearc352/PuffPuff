import AppKit
import Testing
@testable import PuffPuffApp

@MainActor @Suite struct CooldownBubbleTests {
    let p=CGPoint(x:20,y:12)
    @Test func onlyEarnedCompletionShowsTheMoon() {
        var m=CooldownMoon()
        m.completed(at:10)
        m.freshRevisit(anchor:p,at:10,remaining:42)
        #expect(m.frame(at:10,remaining:42)==nil)
        m.earned(anchor:p,began:11,duration:2)
        m.freshRevisit(anchor:p,at:12.9,remaining:43)
        m.completed(at:12.9)
        #expect(m.frame(at:12.9,remaining:43)==nil)
        m.completed(at:13)
        #expect(m.frame(at:13,remaining:43)?.opacity==1)
        #expect(m.frame(at:14.55,remaining:42)!.opacity<0.51)
        #expect(m.frame(at:15,remaining:41)==nil)
        m.completed(at:15.5)
        #expect(m.frame(at:15.5,remaining:40)==nil)
        #expect(RubBubbleCue.moon.guideSymbol=="moon.fill")
        #expect(RubBubbleCue.moon.label==nil && RubBubbleCue.moon.size==PetRubBubble.size)
    }
    @Test func oneFreshRevisitCannotRetriggerTheWholeRest() {
        var m=CooldownMoon()
        m.earned(anchor:p,began:1,duration:2);m.completed(at:3)
        m.freshRevisit(anchor:p,at:4.8,remaining:40)
        #expect(m.frame(at:5.1,remaining:40)==nil)
        m.freshRevisit(anchor:p,at:9.1,remaining:35)
        #expect(m.frame(at:9.1,remaining:35)?.anchor==p)
        m.abort()
        #expect(m.frame(at:9.12,remaining:35)==nil)
        m.freshRevisit(anchor:p,at:9.14,remaining:35)
        #expect(m.frame(at:9.14,remaining:35)==nil)
        m.freshRevisit(anchor:p,at:15.3,remaining:30)
        #expect(m.frame(at:15.3,remaining:30) != nil)
        #expect(m.frame(at:15.4,remaining:0)==nil)
        m.freshRevisit(anchor:p,at:16,remaining:30)
        #expect(m.frame(at:16,remaining:30)==nil)
    }
    @Test func interruptionOrLateWakeCannotReplayTheEnd() {
        var m=CooldownMoon()
        m.earned(anchor:p,began:1,duration:2);m.abort();m.completed(at:3)
        #expect(m.frame(at:3,remaining:43)==nil)
        m.earned(anchor:p,began:5,duration:2);m.completed(at:10)
        #expect(m.frame(at:10,remaining:35)==nil)
        m.reset();m.freshRevisit(anchor:p,at:12,remaining:34)
        #expect(m.frame(at:12,remaining:34)==nil)
    }
}
