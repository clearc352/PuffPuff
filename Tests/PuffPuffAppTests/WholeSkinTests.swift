import Foundation
import simd
import Testing
@testable import PuffPuffApp

@Suite struct WholeSkinTests {
    @Test func shortClickStillReadsBetweenDisplayFrames(){
        var s=SkinPressDynamics();let p=SIMD3<Float>(0.31,0.18,-0.19)
        s.begin(p,at:1);s.release(at:1.006)
        #expect(s.frame(at:1.045).depth>0.47)
        #expect(abs(s.frame(at:1.072).depth-0.81)<0.0001)
        #expect(s.frame(at:1.26).depth<0)
        #expect(s.frame(at:1.60) == .rest)
    }
    @Test func holdsOnSameSpotAndCancellationIsSilent(){
        var s=SkinPressDynamics();let p=SIMD3<Float>(0.28,0.1,0.2)
        s.begin(p,at:1)
        #expect(s.frame(at:2)==s.frame(at:20));#expect(s.frame(at:20).center==p)
        s.move(p + SIMD3<Float>(0,-0.05,0),at:20.1);#expect(s.frame(at:20.1).center.y<0.06)
        s.cancel();#expect(s.frame(at:20.15) == .rest)
    }
    @Test func sharedFieldIsLocalSmoothAndSigned(){
        let s=SkinContactFrame(center:[0.42,-0.109,0.05],depth:0.81)
        #expect(simd_dot(s.displacement(at:s.center),s.axis)<(-0.055))
        let p=s.center + SIMD3<Float>(0,0,0.00001),q=s.center - SIMD3<Float>(0,0,0.00001)
        #expect(simd_distance(s.displacement(at:p),s.displacement(at:q))<0.000001)
        let rim=s.center + SIMD3<Float>(0,0,SkinContactFrame.radius)
        #expect(simd_length(s.displacement(at:rim))<1e-8)
        #expect(s.displacement(at:-s.center) == .zero)
        let crest=s.center + SIMD3<Float>(0,0,0.16)
        #expect(simd_dot(s.displacement(at:crest),s.axis)>0)
    }
    @Test func pickerReportsRestMaterialAtDeformedVisiblePoint(){
        let p=SIMD3<Float>(0.42,-0.008,0.004), vert=[p+SIMD3(0,-0.02,-0.02),p+SIMD3(0,0.02,-0.02),p+SIMD3(0,0,0.02)]
        let mesh=CompactPetPicker(vertices:vert,faces:[.init(a:0,b:1,c:2,belly:false)])
        let press=SkinContactFrame(center:p,depth:0.81);let origin=SIMD3<Float>(1,p.y,p.z)
        let old=mesh.nearest(from:origin,direction:[-1,0,0]);let hit=mesh.nearest(from:origin,direction:[-1,0,0],skin:press)
        #expect((hit?.t ?? 0)>(old?.t ?? 0)+0.04);#expect(abs((hit?.restPoint.x ?? 0)-p.x)<0.0001)
    }
}
