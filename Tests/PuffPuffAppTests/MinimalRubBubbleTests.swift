import AppKit
import Testing
@testable import PuffPuffApp
import PuffPuffInteraction

@MainActor @Suite struct MinimalRubBubbleTests {
    private func cue(_ p:HeadRubFeedbackPhase,_ f:Double=0)->RubBubbleCue {
        RubBubbleCue.make(p,fraction:f,remaining:0,celebrating:false,armed:true)!
    }
    @Test func oneHeartUsesOnlyEarnedTime() {
        #expect(cue(.contact).label == nil && cue(.contact).size==CGSize(width:34,height:24))
        #expect(cue(.active,0.5).label == nil && cue(.active,0.5).ticks==18)
        #expect(cue(.active,0.99).ticks == 35)
        #expect(cue(.paused,0.5).ticks == cue(.active,0.5).ticks)
        #expect(RubBubbleCue.make(.active,fraction:1,remaining:44,celebrating:false,armed:false)==nil)
        #expect(RubBubbleCue.make(.contact,fraction:1,remaining:0,celebrating:true,armed:false)==nil)
    }
    @Test func shortGuidanceDelaysAndDoesNotRepeatPerFrame() {
        var r=MinimalCueRhythm();func shown(_ c:RubBubbleCue,at t:Double)->Bool {r.shows(c,at:t)}
        #expect(shown(cue(.contact),at:0))
        #expect(!shown(cue(.moving),at:1))
        #expect(!shown(cue(.tooFast),at:1.2))
        #expect(shown(cue(.tooFast),at:1.4))
        #expect(!shown(cue(.tooFast),at:2.41))
        #expect(!shown(cue(.tooFast),at:5))
        #expect(shown(cue(.active,0.5),at:5.1))
        #expect(!shown(cue(.edgeGrace),at:5.2))
        #expect(shown(cue(.edgeGrace),at:5.3))
        #expect(cue(.edgeGrace).label=="摸回来")
    }
    @Test func tinyCapsuleDoesNotOverlapPetOrControlOnSmallOrLargeFish() {
        let area=CGRect(x:0,y:0,width:1000,height:800)
        for size in [CGSize(width:120,height:104),CGSize(width:300,height:260)] {
            let pet=CGRect(origin:CGPoint(x:18,y:area.maxY-size.height),size:size)
            let controls=CGRect(x:0,y:area.maxY-430,width:130,height:135)
            for p:HeadRubFeedbackPhase in [.contact,.needsFreshLift,.tooFast,.edgeGrace] {
                let c=cue(p)
                let frame=PetRubBubble.placement(pet:pet,workArea:area,avoiding:[controls],size:c.size)
                #expect(frame != nil)
                if let frame {#expect(!frame.intersects(pet) && !frame.intersects(controls))}
                #expect(c.size.height==24 && c.size.width<=64)
            }
        }
    }
}
