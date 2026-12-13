import Foundation
import Testing
@testable import PuffPuffInteraction

struct BellyComfortBeatsTests {
    typealias Beat=BellyComfortBeats.Beat
    private func s(_ t:Double,_ id:Int=42)->TouchSnapshot{.init(uptime:t,contact:.init(identity:id,x:0.51,y:0.49))}
    @Test func actualGestureEarnsOneSlowPairAndSoftTripleAtMultipleInputRates() {
        for hz in [30.0,60.0,90.0,120.0] {
            var physical=BellySquishSession(),egg=BellyTickleSession(),beats=BellyComfortBeats()
            var heard:[Beat]=[],times:[Double]=[]
            for i in 0...Int(6*hz) {
                let t=Double(i)/hz,point=TouchSnapshot(uptime:t,contact:.init(identity:4,x:0.5+0.030*sin(t*8),y:0.5))
                let onset=physical.consume(point,isVisibleBelly:true)
                let previous=egg.seconds;egg.consume(point,verifiedRaw:true)
                if let b=beats.take(point,verified:true,onset:onset,earned:egg.seconds>previous,seconds:egg.seconds,turns:egg.turns) {
                    heard.append(b);times.append(t)
                }
            }
            #expect(heard == [.onset,.slowPair,.slowPair,.rollingThree,.rollingThree,.rollingThree])
            #expect(times[0]<0.35 && times.last!<3.24)
            #expect(zip(times,times.dropFirst()).allSatisfy{$1-$0>=0.28})
            print("SOOTHING",hz,times)
        }
    }
    @Test func missedOrPausedNotesCannotReplayAndNoMotionCannotPlay() {
        var b=BellyComfortBeats()
        #expect(b.take(s(12),verified:true,onset:true,earned:false,seconds:0,turns:0) == .onset)
        for i in 1...65 {
            let u=Double(i)*0.016
            _=b.take(s(12+u),verified:true,onset:false,earned:true,seconds:u,turns:2)
        }
        b.pause() // boundary during a slow pair
        for i in 66...124 {
            let u=Double(i)*0.016
            #expect(b.take(s(12+u),verified:true,onset:false,earned:i>67,seconds:u,turns:2)==nil)
        }
        // Stationary held finger cannot release a queued note, even if timestamps advance.
        for i in 125...250 {
            #expect(b.take(s(12+Double(i)*0.016),verified:true,onset:false,earned:false,seconds:2.5,turns:2)==nil)
        }
        #expect(b.take(.init(uptime:17,end:.released),verified:false,onset:false,earned:false,seconds:3,turns:2)==nil)
        #expect(b.take(s(18),verified:false,onset:true,earned:true,seconds:3,turns:2)==nil)
        #expect(b.take(s(18.1),verified:true,onset:false,earned:true,seconds:3,turns:2)==nil)
    }
    @Test func noRepeatedOnsetOrWallClockCatchupNorContinuationForNewFinger() {
        var b=BellyComfortBeats()
        #expect(b.take(s(1),verified:true,onset:true,earned:true,seconds:0.1,turns:0) == .onset)
        #expect(b.take(s(1.1),verified:true,onset:true,earned:true,seconds:0.2,turns:0)==nil)
        #expect(b.take(s(3),verified:true,onset:false,earned:true,seconds:2.6,turns:2)==nil)
        #expect(b.take(s(3.01),verified:true,onset:false,earned:true,seconds:2.61,turns:2)==nil)
        #expect(b.take(s(3.03,50),verified:true,onset:false,earned:true,seconds:2.63,turns:2)==nil)
        #expect(b.take(s(3.05,50),verified:true,onset:false,earned:true,seconds:2.65,turns:2)==nil)
    }
}
