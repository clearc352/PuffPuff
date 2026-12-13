import Foundation
import simd
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

@Suite struct RawBellySculptTests {
    @Test func followsTheAcquiredMeshPointThroughCoherentTravelRestAndRelease() {
        var session=BellySquishSession(),requests=0
        let first=SIMD3<Double>(0.34,-0.21,0.08)
        var firstVisual=10.0
        for i in 0...45 {
            let t=Double(i)*0.016
            let x=Double(min(i,25))*0.003
            let center=first+SIMD3(0,0,-x)
            let yes=session.consume(.init(uptime:t,contact:.init(identity:42,x:0.4+x,y:0.4)),isVisibleBelly:true,surfacePoint:center)
            if yes {requests+=1}
            let f=RawBellySculpt.field(native:.rest,belly:session.pose(at:t),raw:true)
            if f.active{firstVisual=min(firstVisual,t)}
        }
        let held=RawBellySculpt.field(native:.rest,belly:session.pose(at:0.72),raw:true)
        #expect(firstVisual <= 0.08 && requests==1 && held.depth>0.4)
        #expect(abs(held.center.z - 0.005)<0.0015)
        #expect(held.displacement(at:-held.center) == .zero)
        _=session.consume(.init(uptime:0.72,end:.released),isVisibleBelly:true)
        let returned=RawBellySculpt.field(native:.rest,belly:session.pose(at:0.72),raw:true)
        let overshoot=RawBellySculpt.field(native:.rest,belly:session.pose(at:0.955),raw:true)
        #expect(held==returned && abs(overshoot.depth+0.20*held.depth)<0.0001)
        #expect(RawBellySculpt.field(native:.rest,belly:session.pose(at:1.28),raw:true) == .rest)
    }
    @Test func noDoubleSculptNoUnverifiedStrokeNoSyntheticRequests() {
        let p=SIMD3<Float>(0.29,-0.23,-0.08)
        var s=BellySquishSession(),n=SkinPressDynamics();n.begin(p,at:0)
        for i in 0...30 {
            _=s.consume(.init(uptime:Double(i)/60,contact:.init(identity:3,x:0.51,y:0.55)),isVisibleBelly:true,surfacePoint:SIMD3<Double>(p))
        }
        #expect(RawBellySculpt.field(native:.rest,belly:s.pose(at:0.5),raw:true) == .rest)
        let clicked=n.frame(at:0.5)
        #expect(RawBellySculpt.field(native:clicked,belly:s.pose(at:0.5),raw:true) == clicked)
        for i in 1...20 {
            _=s.consume(.init(uptime:0.5+Double(i)/60,contact:.init(identity:3,x:0.51+Double(i)*0.004,y:0.55)),isVisibleBelly:true,surfacePoint:SIMD3<Double>(p))
        }
        let rubbing=s.pose(at:0.84)
        #expect(RawBellySculpt.field(native:.rest,belly:rubbing,raw:true).active)
        #expect(RawBellySculpt.field(native:clicked,belly:rubbing,raw:true)==clicked)
        #expect(RawBellySculpt.field(native:.rest,belly:rubbing,raw:false) == .rest)
        s.cancel()
        #expect(RawBellySculpt.field(native:.rest,belly:s.pose(at:0.85),raw:true) == .rest)
    }
}
