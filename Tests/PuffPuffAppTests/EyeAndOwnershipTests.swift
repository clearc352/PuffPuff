import Foundation
import AppKit
import simd
import Testing
@testable import PuffPuffApp

struct EyeAndOwnershipTests {
    @Test func nativePressCannotReturnToEligibilityAfterDraggingOrLeavingOrBeingCovered(){
        let p=CGPoint(x:40,y:40)
        for sample in [(CGPoint(x:44,y:43),PetEyeSide.left as PetEyeSide?,true),(p,.right,true),(p,nil,true),(p,.left,false)]{
            var e=EyePress(eye:.left,down:p);e.sample(sample.0,eye:sample.1,visible:sample.2)
            e.sample(p,eye:.left,visible:true);#expect(!e.eligible)
        }
        var clean=EyePress(eye:.left,down:p);clean.sample(CGPoint(x:43,y:42),eye:.left,visible:true);#expect(clean.eligible)
    }
    @Test func twoAxesAreBoundedAndRefreshHasOneClockThenFallsQuiet(){
        var f=EyeFollow();f.begin(at:10)
        let diagonal=f.advance(at:10.23,target:[8,-8],allowed:true)
        #expect(diagonal.x>0.5 && diagonal.y < -0.5 && simd_length(diagonal)<=1)
        f.begin(at:12.8)
        let up=f.advance(at:13.1,target:[0,1],allowed:true)
        #expect(up.y>0.8 && f.isActive)
        let half=f.advance(at:15.95,target:[0,-1],allowed:true)
        #expect(half.y>0 && half.y<up.y)
        #expect(f.advance(at:16.11,target:[1,1],allowed:true) == .zero && !f.isActive)
        f.begin(at:30);#expect(f.advance(at:30.2,target:[1,1],allowed:false) == .zero && !f.isActive)
    }
    @Test @MainActor func frontReceiverComparesAgainstUnderWindowEvenWhenOurGripCoversIt(){
        #expect(PetWindowOwnership.matches(top:5,under:5,grip:nil,beneathGrip:nil))
        #expect(PetWindowOwnership.matches(top:8,under:5,grip:8,beneathGrip:5))
        #expect(!PetWindowOwnership.matches(top:9,under:5,grip:8,beneathGrip:nil))
        #expect(!PetWindowOwnership.matches(top:8,under:5,grip:8,beneathGrip:9))
        #expect(!PetWindowOwnership.matches(top:-1,under:-1,grip:nil,beneathGrip:nil))
    }
    @Test func theVisibleBridgeRetainsOldTactileBandsButNoNewRawAcquisition(){
        let low:SIMD3<Float>=[0.42,0.058,0.012],overlap:SIMD3<Float>=[0.39,0.1,0.01]
        for p in [low,overlap]{
            let actual=PetSurfaceHit.body(p)
            #expect(actual.dragHead != nil && actual.eye==nil)
            #expect(actual.pettingHead == PetSurfaceHit.originalBody(p,canSeeFront:true).pettingHead)
            #expect(PetSurfaceHit.body(p,canSeeFront:false).dragHead==nil)
        }
        for p:SIMD3<Float> in [[0.43,-0.068,0],[0.43,0.025,0],[0.38,0.028,0.21],[0.10,-0.12,0.48]] {
            #expect(PetSurfaceHit.body(p).dragHead==nil)
        }
        #expect(PetSurfaceHit.body([0.38,0.028,-0.21],closure:0.99).eye==nil)
    }
}

