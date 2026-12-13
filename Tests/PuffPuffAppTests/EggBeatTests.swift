import AppKit
import Testing
@testable import PuffPuffApp

@MainActor struct EggBeatTests {
    let k=EggBeatLease.Key(session:3,egg:7,finger:11)
    @Test func onlyOrdinaryFirstAndBoundedTwoContinuations(){
        var recorded:[NSHapticFeedbackManager.FeedbackPattern]=[]
        var f=TrackpadFeedback(enabled:true){recorded.append($0)}
        f.newEgg(k,began:20,now:20,matched:true)
        for t in [20,20.07,20.171,20.21,20.35,20.512,20.9]{
            f.submitEgg(k,at:t,sample:t,motion:true,active:false)
        }
        #expect(recorded == [.alignment,.alignment,.alignment] && f.eggRequests==[0,171,512] && f.egg==nil)
        let early=f.request(.stroke,at:21.16,active:false), later=f.request(.stroke,at:21.23,active:false);#expect(!early && later)
        let external=f.request(.syncFin,at:22.5,active:false);#expect(!external)
    }
    @Test func depletionOfSharedGateIsNotAQueuedStart(){
        for reason in 0..<4{
            var f=TrackpadFeedback(enabled:reason != 2){_ in}
            if reason==0{_=f.request(.belly,at:0.85,active:false)}
            f.newEgg(k,began:1,now:reason==3 ? 1.05:1,matched:reason != 1)
            f.submitEgg(k,at:1.8,sample:1.8,motion:true,active:false)
            #expect(f.eggRequests.isEmpty && f.egg==nil && f.seenEggs==1)
        }
    }
    @Test func identityGenerationMotionAndLifecycleRevokeBothTails(){
        for kind in 0..<9{
            var f=TrackpadFeedback(enabled:true){_ in}
            f.newEgg(k,began:10,now:10,matched:true);f.submitEgg(k,at:10,sample:10,motion:true,active:false)
            var key=k, t=10.172, sample=10.172
            switch kind{
            case 0:key = .init(session:4,egg:7,finger:11)
            case 1:key = .init(session:3,egg:8,finger:11)
            case 2:key = .init(session:3,egg:7,finger:12)
            case 3:sample=10.11
            case 4:t=10.225;sample=t
            case 5:f.setEnabled(false);f.setEnabled(true)
            case 6:f.cancelEgg("抬指")
            case 7:f.cancelEgg("sleep")
            default:break
            }
            f.submitEgg(key,at:t,sample:sample,motion:kind != 8,active:true)
            f.submitEgg(k,at:10.512,sample:10.512,motion:true,active:true)
            #expect(f.eggRequests==[0] && f.egg==nil)
        }
    }
}
