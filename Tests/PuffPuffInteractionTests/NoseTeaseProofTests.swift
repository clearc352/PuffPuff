import Testing
import simd
@testable import PuffPuffInteraction

struct NoseTeaseProofTests {
    @Test func ineligibleIdleSamplesNeverSeedAndProvedApproachStillFires() {
        var original=NoseTeaseSession(),pruned=NoseTeaseSession(),t=0.0,triggers=0,skips=0
        let rest=SIMD2<Double>(35,30),w=140.0
        for _ in 0..<12 {
            for (offset,dt) in [(0.0,0.04),(0.0,0.04),(0.51,0.04),(0.22,0.04),(0.11,0.04),(0.0,0.05),(0.0,0.1),(0.0,0.1),(0.0,0.1),(0.18,0.08),(0.0,0.08)] {
                t+=dt
                let p=rest+SIMD2<Double>(offset*w,0)
                let should=pruned.requiresProof(distance:simd_distance(p,rest),modelWidth:w)
                if !should {skips+=1}
                let a=original.step(at:t,pointer:p,snout:rest,modelWidth:w,onSnout:offset==0,available:true)
                let b=pruned.step(at:t,pointer:p,snout:rest,modelWidth:w,onSnout:should && offset==0,available:should)
                #expect(a==b)
                if a.didTrigger {triggers+=1}
            }
            for i in 1...600 {
                t+=1.0/60
                let p=rest+SIMD2<Double>(i%8==0 ? 0.49*w:0,0)
                let should=pruned.requiresProof(distance:simd_distance(p,rest),modelWidth:w)
                let a=original.step(at:t,pointer:p,snout:rest,modelWidth:w,onSnout:p==rest,available:true)
                let b=pruned.step(at:t,pointer:p,snout:rest,modelWidth:w,onSnout:should && p==rest,available:should)
                #expect(a==b)
            }
        }
        #expect(triggers>=6);#expect(skips>=12)
    }
}
