import Foundation
import Testing
@testable import PuffPuffApp

struct HeadInteractionTests {
    @Test func oneGrabThresholdIsLogicalAndKeepsTheOriginalOffset() {
        var g=HeadGrab(down:CGPoint(x:130,y:120),start:CGPoint(x:12,y:14))
        #expect(g.position(for:CGPoint(x:133,y:122)) == nil)
        #expect(g.position(for:CGPoint(x:134,y:123)) == CGPoint(x:16,y:17))
        #expect(g.position(for:CGPoint(x:530,y:95)) == CGPoint(x:412,y:-11))
        #expect(g.position(for:CGPoint(x:130,y:120)) == CGPoint(x:12,y:14))
    }
    @Test func onlyNearestAuthoredForeheadCoordinatesCanBeHead() {
        #expect(PetSurfaceHit.body([0.33,0.22,0.05]).dragHead != nil)
        for point:SIMD3<Float> in [[0.43,-0.06,0],[0,0.30,0],[-0.34,0.22,0],[0.15,0.13,0.29],[0.3,-0.29,0]] {
            #expect(PetSurfaceHit.body(point) == .other)
        }
        let eye=PetSurfaceHit.body([0.376,0.028,0.21]);#expect(eye.eye == .left && eye.dragHead == nil && eye.pettingHead == nil)
        #expect(!PetSurfaceHit.empty.acceptsPointer && !PetSurfaceHit.other.acceptsPointer)
    }
    @Test func onlyNonClickGetsTheNewBrowAndNeverAcrossTheEyeOrFin() {
        for p: SIMD3<Float> in [[0.35, 0.245, 0.236],
                                [0.34, 0.161, -0.170], [0.040,0.340,0.04]] {
            let hit = PetSurfaceHit.body(p)
            #expect(hit.pettingHead != nil && hit.dragHead == nil && !hit.acceptsPointer && hit.belly == nil)
        }
        for p: SIMD3<Float> in [[0.36,0.104,0.205], [0.36,0.04,-0.212], [0.30,0.14,0.26],
                                [0.15,0.08,0.38], [-0.10,0.34,0], [0.34,-0.10,0.14], [0.33,0.50,0.1]] {
            #expect(PetSurfaceHit.body(p).pettingHead == nil)
        }
        #expect(PetSurfaceHit.empty.pettingHead == nil && PetSurfaceHit.belly(0).pettingHead == nil)
        let hiddenCrown = PetSurfaceHit.body([0.33,0.22,0.05], canSeeFront: false)
        #expect(hiddenCrown.pettingHead == nil && hiddenCrown.dragHead != nil)
        #expect(PetSurfaceHit.body([0.35,0.245,0.236], canSeeFront: false) == .other)
    }
    @Test func existingHeadAndRawAcquisitionRemainIdenticalAndNewOwnershipIsBounded() {
        var mismatches=0,extra=0,bridge=0,eyes=0
        for x in stride(from: Float(-0.1), through: 0.46, by: 0.012) {
            for y in stride(from: Float(0.01), through: 0.46, by: 0.009) {
                for z in stride(from: Float(-0.28), through: 0.28, by: 0.012) {
                    let side = abs(z - 0.004)
                    let old = x > 0.045 && y > 0.105 + 0.28 * side && y < 0.443
                        && side < 0.22 && x + 1.72 * y > 0.535 && !(side > 0.115 && y < 0.166)
                    let hit = PetSurfaceHit.body([x,y,z])
                    let previous=PetSurfaceHit.originalBody([x,y,z],canSeeFront:true)
                    if hit.pettingHead != previous.pettingHead || (old && hit != previous) {mismatches += 1}
                    if !old && hit.dragHead != nil {
                        if case .bridge=hit,x>0.34,side<0.077,y>0.039+0.16*side,y<0.145 {bridge+=1}
                        else{mismatches+=1}
                    }
                    if hit.eye != nil {eyes+=1;if hit.dragHead != nil || hit.pettingHead != nil {mismatches+=1}}
                    if (hit.acceptsPointer != (hit.dragHead != nil || hit.eye != nil)) {mismatches+=1}
                    if hit.pettingHead != nil && !old { extra += 1 }
                }
            }
        }
        #expect(mismatches==0 && extra>0 && eyes>0 && bridge>0)
    }

    @Test func internalSeamCanBeCrossedButDockAndOuterGapsCannot() {
        let l=PetDragScreen(frame:CGRect(x:-1000,y:0,width:1000,height:800),usable:CGRect(x:-1000,y:50,width:1000,height:725))
        let r=PetDragScreen(frame:CGRect(x:0,y:0,width:1400,height:900),usable:CGRect(x:0,y:0,width:1400,height:875))
        for size in [PetDisplayScale.standard.windowSize,PetDisplayScale.compact.windowSize] {
            let from=CGPoint(x:-100,y:210),pointer=CGPoint(x:20,y:280)
            #expect(PetDragScreen.place(from,size:size,pointer:pointer,screens:[l,r],final:false) == from)
            #expect(PetDragScreen.place(from,size:size,pointer:pointer,screens:[l,r],final:true).x == 0)
            let drop=PetDragScreen.place(CGPoint(x:-1250,y:-300),size:size,pointer:CGPoint(x:-999,y:0),screens:[l,r],final:false)
            #expect(drop==CGPoint(x:-1000,y:50))
        }
    }
}

