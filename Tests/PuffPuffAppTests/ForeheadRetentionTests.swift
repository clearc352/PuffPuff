import Testing
import Foundation
import PuffPuffInteraction
@testable import PuffPuffApp

struct ForeheadRetentionTests{
    func c(_ x:Double,_ id:Int=1)->TouchContact{TouchContact(identity:id,x:x,y:0.50)!}
    let p=CGPoint(x:100,y:120),strict=PetSurfaceHit.crown(0.20),rim=PetSurfaceHit.continuationBrow(0.30)
    func begun(_ size:PetDisplayScale = .standard)->ForeheadRetention{
        var s=ForeheadRetention()
        _=s.sample(c(0.4),strict,point:p,at:10,scale:size,new:true,eligible:true)
        for i in 1...12{_=s.sample(c(0.4+Double(i)*0.002),strict,point:p,at:10+Double(i)/100,scale:size,new:false,eligible:true)}
        return s
    }
    @Test func strictAcquisitionAndDragPassThroughDoNotGrow(){
        #expect(rim.pettingHead==nil && rim.dragHead==nil && !rim.acceptsPointer && rim.belly==nil)
        for disallowed in [rim,.other,.empty,.gripOnly(0.2),.belly(0.2)]{
            var s=ForeheadRetention()
            let a=s.sample(c(0.4),disallowed,point:p,at:1,scale:.standard,new:true,eligible:true)
            let b=s.sample(c(0.42),strict,point:p,at:1.03,scale:.standard,new:false,eligible:true)
            #expect(a==nil && b==nil)
        }
    }
    @Test func boundedInBothSizesAndNoCreepingAnchor(){
        for size in PetDisplayScale.allCases{
            var s=begun(size),t=10.12
            let span=max(10,18*CGFloat(size.rawValue)/100)
            for fraction in [0.25,0.50,0.74,0.99]{
                t+=0.020
                let h=s.sample(c(0.424+(t-10.12)*0.1),rim,point:.init(x:p.x+span*fraction,y:p.y),at:t,scale:size,new:false,eligible:true)
                #expect(h != nil)
            }
            let out=s.sample(c(0.44),rim,point:.init(x:p.x+span*1.05,y:p.y),at:t+0.021,scale:size,new:false,eligible:true)
            let re=s.sample(c(0.442),strict,point:p,at:t+0.042,scale:size,new:false,eligible:true)
            #expect(out==nil && re==nil && s.softEntries==1)
        }
    }
    @Test func qualifiedContactGetsTwoPreviouslyLostExcursionsNotANewTouch() {
        for size in PetDisplayScale.allCases {
            var s=begun(size), old=begun(size)
            let scale=CGFloat(size.rawValue)/100
            let far=CGPoint(x:p.x+20*scale,y:p.y)
            var t=10.12, x=0.424
            for _ in 0..<2 {
                t+=0.025;x+=0.003
                #expect(s.sample(c(x),strict,point:p,at:t,scale:size,new:false,eligible:true,provenRub:true) != nil)
                _=old.sample(c(x),strict,point:p,at:t,scale:size,new:false,eligible:true)
                for j in 0..<18 {
                    t+=0.025;x+=j<9 ? 0.003 : -0.003
                    #expect(s.sample(c(x),.extendedBrow(0.4),point:far,at:t,scale:size,new:false,eligible:true) != nil)
                    #expect(old.sample(c(x),.extendedBrow(0.4),point:far,at:t,scale:size,new:false,eligible:true) == nil)
                }
            }
            #expect(s.extended && s.softEntries==2)
            let outside=CGPoint(x:p.x+max(18,32*scale)+1,y:p.y)
            #expect(s.sample(c(x+0.003),rim,point:outside,at:t+0.025,scale:size,new:false,eligible:true)==nil)
            #expect(s.sample(c(x+0.006),strict,point:p,at:t+0.050,scale:size,new:false,eligible:true)==nil)
            #expect(s.sample(c(x),.extendedBrow(0),point:far,at:t+0.1,scale:size,new:true,eligible:true)==nil)
        }
    }
    @Test func extensionNeverArmsCaptureAndExpiresEvenWithContinuedMovement() {
        let far=PetSurfaceHit.extendedBrow(0)
        #expect(!far.acceptsPointer && far.dragHead==nil && far.pettingHead==nil && far.belly==nil)
        var s=begun()
        _=s.sample(c(0.427),strict,point:p,at:10.15,scale:.standard,new:false,eligible:true,provenRub:true)
        for i in 1...55 {
            let x=0.427+0.028*sin(Double(i)*0.12)
            _=s.sample(c(x),far,point:p,at:10.15+Double(i)*0.025,scale:.standard,new:false,eligible:true)
        }
        #expect(s.extended)
        #expect(s.sample(c(0.50),far,point:p,at:11.63,scale:.standard,new:false,eligible:true)==nil)
    }
    @Test func noPreservationThroughWrongSurfaceInvalidHandOrStationary(){
        for kind in 0...8{
            var s=begun();let q=CGPoint(x:p.x+4,y:p.y)
            let a=s.sample(c(0.428),rim,point:q,at:10.14,scale:.standard,new:false,eligible:true);#expect(a != nil)
            var last:Double?=0
            switch kind{
            case 0:last=s.sample(c(0.43),.belly(0),point:q,at:10.16,scale:.standard,new:false,eligible:true)
            case 1:last=s.sample(c(0.43),.empty,point:q,at:10.16,scale:.standard,new:false,eligible:true)
            case 2:last=s.sample(c(0.43),.other,point:q,at:10.16,scale:.standard,new:false,eligible:true)
            case 3:last=s.sample(c(0.43,2),rim,point:q,at:10.16,scale:.standard,new:false,eligible:true)
            case 4:last=s.sample(nil,rim,point:q,at:10.16,scale:.standard,new:false,eligible:true)
            case 5:last=s.sample(c(0.43),rim,point:q,at:10.16,scale:.standard,new:false,eligible:false)
            case 6:last=s.resolve(rim,point:q,at:10.30,scale:.standard)
            case 7:for i in 1...65{last=s.sample(c(0.428),rim,point:q,at:10.14+Double(i)*0.01,scale:.standard,new:false,eligible:true)}
            default:for i in 1...105{last=s.sample(c(0.428+Double(i)*0.0012),rim,point:q,at:10.14+Double(i)*0.01,scale:.standard,new:false,eligible:true)}
            }
            #expect(last==nil)
        }
    }

    @Test func shallowOutlineCanRecoverWithoutFundingTimeOrAnotherBout() {
        for size in PetDisplayScale.allCases {
            var keep=ForeheadRetention(),session=HeadPettingSession(crescendo:true)
            var t=100.0,seq=0
            func step(_ hit:PetSurfaceHit,_ whereAt:CGPoint,_ fresh:Bool=false) -> (Double?,Bool) {
                t+=1/60.0;seq+=1
                let finger=c(0.5+0.026*sin(Double(seq)*2 * .pi/45))
                let h=keep.sample(finger,hit,point:whereAt,at:t,scale:size,new:fresh,eligible:true,provenRub:session.progressState == .qualifiedBout)
                let fire=session.consume(.init(uptime:t,contact:finger),headHit:h,allowsFeedback:true,pauseAtEdge:keep.isSuspended || keep.resumed)
                return(h,fire)
            }
            for i in 0..<115 { _=step(strict,p,i==0) }
            let before=session.qualifyingSeconds
            #expect(before>1 && session.qualifyingBouts==1)
            let off=CGPoint(x:p.x+3,y:p.y+1)
            // Display timer may notice the gap before the physical source's next snapshot.
            let entered=keep.waitOnEdge(.empty,point:off,at:t+0.005,scale:size); #expect(entered)
            for _ in 0..<9 {
                let r=step(.empty,off)
                #expect(r.0==nil && !r.1 && !session.hasFreshRubMotion(at:t) && session.celebrationGeneration==0)
            }
            #expect(keep.isSuspended && session.qualifyingSeconds==before && session.qualifyingBouts==1)
            let first=step(strict,p)
            #expect(first.0 != nil && keep.resumed && !first.1 && session.qualifyingSeconds==before)
            for _ in 0..<380 { _=step(strict,p) }
            #expect(session.qualifyingSeconds==HeadPettingSession.eggQualifyingSeconds && session.qualifyingBouts==1 && session.celebrationGeneration==1)
            for _ in 0..<30 { _=step(.empty,off) }
            _=step(strict,p)
            #expect(!keep.isSuspended && !session.hasActiveContact && session.progressState == .needsFreshLift)
        }
    }

    @Test func actualExitOrChangedOwnerStillRequiresAFreshPhysicalLanding() {
        for size in PetDisplayScale.allCases {
            for hit:PetSurfaceHit in [.eye(.left),.eye(.right),.bridge(0,.blank),.other,.belly(0),.gripOnly(0)] {
                var s=begun(size)
                let entered=s.waitOnEdge(hit,point:p,at:10.13,scale:size); #expect(!entered)
                #expect(s.sample(c(0.43),hit,point:p,at:10.14,scale:size,new:false,eligible:true)==nil)
                #expect(!s.isSuspended && s.sample(c(0.433),strict,point:p,at:10.16,scale:size,new:false,eligible:true)==nil)
            }
            for reason in 0...4 {
                var s=begun(size)
                let entered=s.waitOnEdge(.empty,point:p,at:10.13,scale:size); #expect(entered)
                switch reason {
                case 0: _=s.sample(c(0.43),.empty,point:CGPoint(x:p.x+15,y:p.y),at:10.14,scale:size,new:false,eligible:true)
                case 1: _=s.sample(c(0.43),strict,point:p,at:10.14,scale:size,new:false,eligible:false)
                case 2: _=s.sample(c(0.43,2),strict,point:p,at:10.14,scale:size,new:false,eligible:true)
                case 3: _=s.sample(nil,strict,point:p,at:10.14,scale:size,new:false,eligible:true)
                default: _=s.sample(c(0.43),strict,point:p,at:10.40,scale:size,new:false,eligible:true)
                }
                #expect(!s.isSuspended && s.sample(c(0.431),strict,point:p,at:10.42,scale:size,new:false,eligible:true)==nil)
            }
        }
    }
}
