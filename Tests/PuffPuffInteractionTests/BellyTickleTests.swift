import Foundation
import Testing
@testable import PuffPuffInteraction

struct BellyTickleTests {
    func dot(_ t:Double,_ x:Double,_ y:Double=0.5,_ id:Int=19)->TouchSnapshot {
        .init(uptime:t,contact:.init(identity:id,x:x,y:y))
    }
    func stroke(_ s:inout BellyTickleSession,from t:Double,forSeconds seconds:Double,vertical:Bool=false,owns:Bool=true,dt:Double=1/75.0)->Int {
        var n=0
        for i in 0...Int(seconds/dt) {
            let x=0.5+0.030*sin(Double(i)*dt*8)
            if s.consume(dot(t+Double(i)*dt,vertical ? 0.5:x,vertical ? x:0.5),verifiedRaw:owns){n+=1}
        };return n
    }
    @Test func effectiveMotionBuildsThenAwardsExactlyOnceWithNoLiftAndASeparateCooldown() throws {
        for dt in [1/30.0,1/75.0,1/120.0] {
            for vertical in [false,true] {
                var s=BellyTickleSession()
                #expect(stroke(&s,from:10,forSeconds:2.0,vertical:vertical,dt:dt)==0)
                #expect(s.frame(at:12).lids>0.04 && !s.frame(at:12).isRevealing)
                #expect(stroke(&s,from:12.02,forSeconds:4.2,vertical:vertical,dt:dt)==1)
                let t=try #require(s.awardTime)
                #expect(t>=13.2 && t<14.5)
                #expect(s.frame(at:t+0.81).isRevealing && abs(s.frame(at:t+0.81).roll)>0.8)
                _=s.consume(.init(uptime:t+0.85,end:.released),verifiedRaw:false)
                #expect(s.frame(at:t+1).isRevealing)
                #expect(s.frame(at:t+BellyTickleSession.duration+0.01) == .rest)
                #expect(stroke(&s,from:t+3,forSeconds:4,dt:dt)==0)
                #expect(!s.cooling(at:t+30) && stroke(&s,from:t+30,forSeconds:4.5,dt:dt)==1)
            }
        }
    }
    @Test func stationaryFlyByNoiseNativeOrUnownedSamplesCannotEarn() {
        var s=BellyTickleSession()
        for i in 0...500 {_=s.consume(dot(Double(i)/60,0.50+0.001*sin(Double(i))),verifiedRaw:true)}
        #expect(s.awardTime==nil && s.seconds==0)
        for i in 0...300 {_=s.consume(dot(10+Double(i)/60,0.40+Double(i)*0.001),verifiedRaw:true)}
        #expect(s.awardTime==nil && s.turns<2)
        s.interrupt()
        #expect(stroke(&s,from:20,forSeconds:6,owns:false)==0 && s.seconds==0)
        #expect(stroke(&s,from:26.1,forSeconds:6,owns:true)==0) // quarantine until true lift
        _=s.consume(.init(uptime:32.2,end:.released),verifiedRaw:false)
        #expect(stroke(&s,from:32.3,forSeconds:4.5)==1)
    }
    @Test func missingOrReplacedFingerAndStaleBurstsCannotFinishProgress() {
        var s=BellyTickleSession()
        #expect(stroke(&s,from:0,forSeconds:2.6)==0 && s.turns>1)
        _=s.consume(dot(2.7,0.53,0.5,22),verifiedRaw:true)
        #expect(stroke(&s,from:2.71,forSeconds:4.4)==0 && s.seconds==0)
        _=s.consume(.init(uptime:7.2,end:.released),verifiedRaw:false)
        _=stroke(&s,from:7.3,forSeconds:2.6)
        #expect(stroke(&s,from:12,forSeconds:1.6)==0)
        let oldSeconds=s.seconds
        _=s.consume(dot(12.2,0.3),verifiedRaw:true)
        #expect(s.seconds==oldSeconds && s.awardTime==nil)
    }
    @Test func qualifiedShowHasContinuousEndpointsAndStopsOnCompetingOwnership() throws {
        var s=BellyTickleSession()
        _=stroke(&s,from:0,forSeconds:4.8)
        let t=try #require(s.awardTime)
        #expect(abs(s.frame(at:t).roll)>0.24 && s.frame(at:t).inflation>0.60 && s.frame(at:t).lids>0.30)
        #expect(abs(s.frame(at:t+1.05).roll)>0.80)
        #expect(s.frame(at:t+BellyTickleSession.duration-0.001).lids<0.001 && abs(s.frame(at:t+BellyTickleSession.duration-0.001).roll)<0.001)
        s.interrupt()
        #expect(s.frame(at:t+1) == .rest && s.cooling(at:t+1))
    }
    @Test func awardContinuesTheExistingInflationAndKeepsASoftLanding() throws {
        var s=BellyTickleSession(), previous=BellyTickleFrame.rest
        for i in 0...380 {
            let t=Double(i)/75
            let did=s.consume(dot(t,0.5+0.030*sin(t*8)),verifiedRaw:true)
            let now=s.frame(at:t)
            if did {
                #expect(previous.inflation>0.65 && abs(previous.roll)>0.23)
                #expect(abs(now.roll-previous.roll)<0.02 && abs(now.inflation-previous.inflation)<0.02)
                break
            }
            previous=now
        }
        let t=try #require(s.awardTime)
        func f(_ age:Double)->BellyTickleFrame {s.frame(at:t+age)}
        #expect(f(1.13).inflation>1 && f(1.7).inflation>1 && abs(f(0.83).roll)>0.94)
        #expect(f(1.11).open>0.5 && f(2.63).lids>0.6)
        #expect(f(2.72).inflation<f(2.15).inflation && f(BellyTickleSession.duration+0.01) == .rest)
        let frames=(0...Int(100*BellyTickleSession.duration)+1).map{f(Double($0)/100)}
        #expect(zip(frames,frames.dropFirst()).allSatisfy{abs($1.roll-$0.roll)<0.045 && abs($1.inflation-$0.inflation)<0.05})
    }
    @Test func thirdWaveTipsBeforeGrowingAndNeverGrantsTheRewardOnLift() throws {
        for dir in [-1.0,1.0] {
            var s=BellyTickleSession(), first:Double?
            for i in 0...190 {
                let t=Double(i)/60
                _=s.consume(dot(t,0.5+dir*0.030*sin(t*8)),verifiedRaw:true)
                if BellyTickleSession.comfortStage(seconds:s.seconds,turns:s.turns)==3 {first=first ?? t}
                else {#expect(s.frame(at:t).inflation==0 && s.frame(at:t).roll==0)}
                if let b=first,t-b>=0.6 {break}
            }
            let b=try #require(first)
            let tip=s.frame(at:b+0.44)
            #expect(tip.pitch < -0.23 && abs(tip.roll)>0.16 && tip.inflation==0)
            _=s.consume(.init(uptime:b+0.62,end:.released),verifiedRaw:false)
            let full=s.frame(at:b+1.04)
            #expect(full.inflation>0.50 && full.body(.neutral).axes.z>1.11 && !full.isRevealing)
            #expect(s.awardTime==nil && s.seconds==0 && s.frame(at:b+2.19) == .rest)
            s.interrupt();#expect(s.frame(at:b+0.85) == .rest)
        }
    }
    @Test func unverifiedThirdStageStopsImmediately() {
        var s=BellyTickleSession()
        _=stroke(&s,from:4,forSeconds:2.80)
        #expect(s.frame(at:6.80).inflation>0.2 && s.awardTime==nil)
        s.consume(dot(6.82,0.55),verifiedRaw:false)
        #expect(s.frame(at:6.83) == .rest && s.seconds==0 && s.awardTime==nil)
    }

    @Test func recontactOrHoldingStillNeverErasesAVisibleOffer() {
        for hz in [30.0,60,120] {
            for direction in [-1.0,1.0] {
                let dt=1/hz, n=Int(2.90*hz), end=Double(n)*dt
                let pos:(Double)->Double={0.5+direction*0.030*sin($0*8)}
                var source=BellyTickleSession()
                for i in 0...n {
                    let t=Double(i)*dt
                    source.consume(dot(t,pos(t)),verifiedRaw:true,surface:[0.2,-0.18,0.06])
                }
                let raised=source.frame(at:end)
                #expect(raised.inflation>0.60 && abs(raised.roll)>0.43)
                for action in ["lift","hold","retouch","fast","edge"] {
                    var s=source, previous=raised
                    if action=="lift" || action=="retouch" {
                        s.consume(.init(uptime:end,end:.released),verifiedRaw:false)
                    } else if action=="edge" {
                        s.leaveVisiblePatch(at:end)
                        s.consume(dot(end+dt,pos(end)),verifiedRaw:false)
                    }
                    var sawIdle=false, lastAir=raised.inflation
                    for i in 1...Int(2.15*hz) {
                        let age=Double(i)*dt, t=end+age
                        if action=="hold" {s.consume(dot(t,pos(end)),verifiedRaw:true)}
                        if action=="fast" {s.consume(dot(t,0.85),verifiedRaw:true)}
                        if action=="retouch" && age>0.20 {s.consume(dot(t,0.5,0.5,71),verifiedRaw:true)}
                        let f=s.frame(at:t)
                        #expect(!f.isRevealing && s.awardTime==nil)
                        #expect(abs(f.roll-previous.roll)<1.2*dt && abs(f.inflation-previous.inflation)<1.55*dt)
                        #expect(abs(f.anchorWeight-previous.anchorWeight)<2.1*dt)
                        if action != "hold" && action != "fast" {
                            #expect(abs(f.roll)<=abs(raised.roll)+0.00001)
                            #expect(f.inflation<=lastAir+0.00001)
                        }
                        if f.yieldsToIdle {sawIdle=true}
                        previous=f;lastAir=f.inflation
                    }
                    #expect(sawIdle && previous == .rest && s.seconds==0 && s.turns==0)
                }
            }
        }
    }

    @Test func fullRewardExhalesThenPaddlesThroughUprightWithoutLosingItsCooldown() throws {
        var s=BellyTickleSession()
        _=stroke(&s,from:0,forSeconds:4.5)
        let t=try #require(s.awardTime)
        s.consume(.init(uptime:t+0.6,end:.released),verifiedRaw:false)
        func f(_ dt:Double)->BellyTickleFrame {s.frame(at:t+dt)}
        let full=f(1.86), breath=f(2.25), paddle=f(2.56), overlap=f(3.20), rebound=f(3.45)
        #expect(BellyTickleSession.feedbackWindow==3.12 && BellyTickleSession.duration==3.72)
        #expect(breath.inflation<full.inflation*0.85 && abs(breath.roll)>abs(full.roll)*0.9)
        #expect(max(paddle.left,paddle.right)>0.09 && paddle.open>0 && paddle.lids>0.4)
        #expect(overlap.yieldsToIdle && abs(overlap.roll)>0.03 && overlap.inflation>0.02)
        #expect(rebound.roll*full.roll<0 && abs(rebound.roll)<0.09 && rebound.lift>0)
        #expect(f(3.73) == .rest && s.cooling(at:t+29.99) && !s.cooling(at:t+30))
        let seq=(0...115).map {f(1.86+Double($0)/60)}
        #expect(zip(seq,seq.dropFirst()).allSatisfy{abs($0.roll-$1.roll)<0.035 && abs($0.inflation-$1.inflation)<0.022})
    }

    @Test func earlyLiftAndRetouchUseTheActualPartialPoseAndDoNotTransferScore() {
        var s=BellyTickleSession()
        _=stroke(&s,from:0,forSeconds:1.58)
        let start=s.frame(at:1.58)
        #expect(start.inflation==0 && abs(start.roll)>0.02)
        s.consume(.init(uptime:1.58,end:.released),verifiedRaw:false)
        let partial=s.frame(at:1.62)
        s.consume(dot(1.62,0.5,0.5,71),verifiedRaw:true)
        #expect(s.frame(at:1.62)==partial && partial.inflation==0 && abs(partial.roll)<0.50)
        #expect(s.seconds==0 && s.turns==0 && !s.cooling(at:1.62))
        for i in 1...135 {
            let t=Double(i)/75
            s.consume(dot(1.62+t,0.5+0.03*sin(8*t),0.5,71),verifiedRaw:true)
            if t<1.10 {#expect(s.frame(at:1.62+t).inflation==0)}
        }
        #expect(s.seconds>=1.25 && s.seconds<1.81 && s.awardTime==nil)
        #expect(abs(s.frame(at:3.42).roll)>0.25)
    }

    @Test func hardLossStillCancelsBothTheLandingAndTheAward() throws {
        var s=BellyTickleSession()
        _=stroke(&s,from:0,forSeconds:2.8)
        s.consume(.init(uptime:2.81,end:.released),verifiedRaw:false)
        #expect(s.frame(at:3.12).inflation>0.2)
        s.interrupt()
        #expect(s.frame(at:3.13) == .rest && s.awardTime==nil)
        _=stroke(&s,from:4,forSeconds:4.8)
        let t=try #require(s.awardTime)
        #expect(s.frame(at:t+2.3).isRevealing)
        s.consume(.init(uptime:t+2.3,end:.cancelled),verifiedRaw:false)
        #expect(s.frame(at:t+2.31) == .rest && s.cooling(at:t+2.31))
    }
}
