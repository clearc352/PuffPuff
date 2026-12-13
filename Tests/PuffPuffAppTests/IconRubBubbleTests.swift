import AppKit
import Testing
@testable import PuffPuffApp
import PuffPuffInteraction

@MainActor @Suite struct IconRubBubbleTests {
    @Test func allAdviceHasADistinctNativeGlyphInsteadOfText() {
        let phases:[HeadRubFeedbackPhase]=[.returnSuggested,.tooFast,.edgeGrace,.needsFreshLift]
        let cues=phases.compactMap{RubBubbleCue.make($0,fraction:0.5,remaining:0,celebrating:false,armed:true)}
        let symbols=cues.compactMap(\.guideSymbol)
        #expect(Set(symbols).count==4 && cues.count==4)
        for symbol in symbols {#expect(NSImage(systemSymbolName:symbol,accessibilityDescription:nil) != nil)}
        for cue in cues {#expect(cue.size == PetRubBubble.size && !cue.title.isEmpty)}
        for p:HeadRubFeedbackPhase in [.contact,.moving,.active,.paused] {
            let cue=RubBubbleCue.make(p,fraction:0.5,remaining:0,celebrating:false,armed:true)
            #expect(cue?.guideSymbol==nil && cue?.ticks==18)
        }
    }
    @Test func outlineAndTailFitEachOrientationOutsideBothModelSizes() {
        let app=CGRect(x:0,y:0,width:1100,height:800)
        for size in [CGSize(width:120,height:104),CGSize(width:300,height:260)] {
            let pet=CGRect(origin:CGPoint(x:480,y:300),size:size)
            let candidates:[(CGPoint,RubTail)]=[(.init(x:pet.midX-17,y:pet.maxY+3),.down),
                (.init(x:pet.midX-17,y:pet.minY-27),.up),(.init(x:pet.maxX+3,y:pet.midY-12),.left),
                (.init(x:pet.minX-37,y:pet.midY-12),.right)]
            var exclusions:[CGRect]=[]
            for (_,expected) in candidates {
                guard let f=PetRubBubble.placement(pet:pet,workArea:app,avoiding:exclusions) else{Issue.record("Missing placement");return}
                exclusions.append(f)
                let direction=RubTail.towards(pet:pet,from:f)
                #expect(direction==expected && !f.intersects(pet))
                let box=CGRect(origin:.zero,size:f.size), outline=direction.outline(in:box)
                #expect(box.contains(outline.bounds) && outline.contains(direction.body(in:box).centerForIconTest))
                let tail:CGPoint
                switch direction {case .down:tail=CGPoint(x:box.midX+1,y:2);case .up:tail=CGPoint(x:box.midX+1,y:box.maxY-2)
                case .left:tail=CGPoint(x:2,y:box.midY+1);case .right:tail=CGPoint(x:box.maxX-2,y:box.midY+1)}
                #expect(outline.contains(tail) && !direction.body(in:box).contains(tail))
            }
        }
    }
}
private extension CGRect {var centerForIconTest:CGPoint {CGPoint(x:midX,y:midY)}}
