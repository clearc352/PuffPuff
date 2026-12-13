import Testing
import AppKit
import simd
import PuffPuffInteraction
@testable import PuffPuffApp

struct ForeheadAccessTests {
    @Test func onlyRealTurnEntersAndFencesCannotRearm() {
        func path(_ xs:[Double],_ ys:[Double],forbid:Bool=false,swap:Bool=false)->[Bool] {
            var s=ForeheadApproach();var hits=[Bool]()
            for i in xs.indices {
                if i==2 && forbid{s.forbid()}
                hits.append(s.step(TouchContact(identity:swap && i>=2 ? 2:1,x:0.45+ys[i],y:0.4)!,screen:CGPoint(x:50+xs[i],y:120),at:100+Double(i)*0.022,head:i>0))
            }
            return hits
        }
        let rub=[-6.0,0,1,2,3,2,1,0,0]
        let pad=rub.map{$0/900}
        #expect(path(rub,pad).contains(true))
        #expect(!path(rub,pad,forbid:true).contains(true))
        #expect(!path(rub,pad,swap:true).contains(true))
        #expect(!path(rub,Array(repeating:0,count:rub.count)).contains(true))
        #expect(!path(Array(repeating:2,count:rub.count),pad).contains(true))
        #expect(!path((0..<9).map(Double.init),pad).contains(true))
    }
    @MainActor @Test func actuallyVisibleFourSizesAndBothSidesAcquireABroaderContinuousBrow() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for size in PetDisplayScale.allCases {
            let f=Double(size.rawValue)/100
            let scene=try CompactPetScene(size:size.windowSize,extent:0.44,restingYaw:.pi/15,asset:root.appendingPathComponent("model/PufferRuntime.usdz"))
            for yaw in [-0.46,0.46] {
                scene.apply(.rest,heading:yaw-IdleFacing.authoredYaw,hoverX:0,mouth:.rest)
                var old=0,now=0,errors=0, samples=0
                for y in stride(from:40,to:Int(size.windowSize.height),by:2) {
                    for x in stride(from:0,to:Int(size.windowSize.width),by:2) {
                        let h=scene.hit(CGPoint(x:x,y:y));samples+=1
                        if h.pettingHead != nil {old+=1}
                        let n=h.rubSurface
                        if n.pettingHead != nil {now+=1}
                        if h.eye != nil || h.fin != nil || h.belly != nil || h == .empty || h == .snout {
                            if n.pettingHead != nil {errors+=1}
                        }
                    }
                }
                print("ACCESS mesh",size.rawValue,yaw,"strict/accessible sampled points",old,now,"other-surface errors",errors,"step2pt",samples)
                #expect(old>Int(12*f) && Double(now)>Double(old)*1.07 && errors==0)
            }
        }
    }
}
