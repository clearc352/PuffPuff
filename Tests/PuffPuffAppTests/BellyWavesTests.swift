import AppKit
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

@MainActor @Suite struct BellyWavesTests {
    let p=CGPoint(x:40,y:50)
    @Test func theThreeLinesRequireRealAccumulatedMotionAndTurns(){
        var x=BellyWaveTrail()
        x.record(id:2,at:1,arrival:1,anchor:p,seconds:0,turns:0)
        #expect(x.frame(at:1)?.lines==1)
        x.record(id:2,at:1.1,arrival:1.11,anchor:p,seconds:2.5,turns:0)
        #expect(x.frame(at:1.11)?.lines==2)
        x.record(id:2,at:1.14,arrival:1.15,anchor:p,seconds:1.2,turns:1)
        #expect(x.frame(at:1.15)?.lines==2)
        x.record(id:2,at:1.17,arrival:1.18,anchor:p,seconds:1.25,turns:1)
        #expect(x.frame(at:1.18)?.lines==3)
        #expect(x.frame(at:1.40)==nil)
        x.record(id:2,at:2,arrival:2.3,anchor:p,seconds:2.4,turns:3)
        #expect(x.frame(at:2.3)==nil)
    }
    @Test func cleanLiftFadesOnlyVisibleWavesAndAbortClearsImmediately(){
        var x=BellyWaveTrail()
        x.record(id:8,at:3.14,arrival:3.14,anchor:p,seconds:2.3,turns:2)
        x.lift(at:3.16,arrival:3.16,shown:.belly(2))
        #expect(x.frame(at:3.16)?.lines==2)
        #expect(abs((x.frame(at:3.81)?.opacity ?? -1)-0.5)<0.0001)
        #expect(x.frame(at:4.47)==nil)
        x.record(id:8,at:5,arrival:5,anchor:p,seconds:1,turns:1)
        x.lift(at:5.05,arrival:5.05,shown:.moon)
        #expect(!x.isFading)
        x.record(id:8,at:6.02,arrival:6.02,anchor:p,seconds:1,turns:1)
        x.suspend();x.lift(at:6.08,arrival:6.08,shown:.belly(2))
        #expect(!x.isFading && x.frame(at:6.08)==nil)
        x.record(id:8,at:7,arrival:7,anchor:p,seconds:1,turns:1)
        x.lift(at:7.01,arrival:7.01,shown:.belly(2))
        x.record(id:9,at:7.10,arrival:7.1,anchor:p,seconds:0,turns:0)
        #expect(!x.isFading && x.frame(at:7.10)?.lines==1)
    }
    @Test func thirdWaveIsHeldAfterLiftAndHardCancelRemovesItImmediately(){
        var x=BellyWaveTrail()
        x.record(id:8,at:8,arrival:8,anchor:p,seconds:1.25,turns:1)
        x.lift(at:8.02,arrival:8.02,shown:.belly(3))
        #expect(x.frame(at:8.44)?.lines==3 && x.frame(at:8.44)?.opacity==1)
        #expect(abs((x.frame(at:9.11)?.opacity ?? -1)-0.5)<0.0001)
        #expect(x.frame(at:9.78)==nil)
        x.record(id:9,at:10,arrival:10,anchor:p,seconds:1.34,turns:1)
        x.lift(at:10.02,arrival:10.02,shown:.belly(3))
        x.suspend()
        #expect(x.frame(at:10.08)==nil)
    }
    @Test func ordinaryGentleSingleReturnDoesNotRequireTheEasterEggThreshold(){
        var rub=BellyTickleSession()
        for i in 0...120 {
            let t=Double(i)/60, x = t < 0.85 ? 0.49 + t*0.105 : 0.49 + (1.7-t)*0.105
            _=rub.consume(.init(uptime:t,contact:.init(identity:7,x:x,y:0.5)),verifiedRaw:true)
            if t>1.36 && t<1.65 {
                #expect(BellyWaveTrail.lines(seconds:rub.seconds,turns:rub.turns)==3)
                #expect(rub.seconds < 2.05 && rub.turns==1 && rub.awardTime==nil)
            }
        }
    }
    @Test func lowerSideNeverCoversFishOrSwitchesToForeheadSpace() throws {
        let screen=CGRect(x:-400,y:80,width:840,height:600)
        for size in [CGSize(width:120,height:104),CGSize(width:300,height:260)] {
            for x in [screen.minX,screen.midX-size.width/2,screen.maxX-size.width] {
                for y in [screen.minY,screen.midY-size.height/2,screen.maxY-size.height] {
                    let fish=CGRect(origin:.init(x:x,y:y),size:size)
                    let f=try #require(PetRubBubble.placement(pet:fish,workArea:screen,avoiding:[],belly:true))
                    #expect(screen.insetBy(dx:4,dy:4).contains(f) && !f.intersects(fish) && f.midY<fish.midY)
                    let fallback=PetRubBubble.placement(pet:fish,workArea:screen,avoiding:[f],belly:true)
                    if let q=fallback {#expect(!q.intersects(fish) && !q.intersects(f) && q.midY<fish.midY)}
                }
            }
        }
    }
}
