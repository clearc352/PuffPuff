import Testing
import Foundation
@testable import PuffPuffApp

struct EyeTouchReflexTests {
    @Test func singleBlinkClosesQuicklyAndReopensSoftly(){
        var r=EyeTouchReflex();r.click(.left,at:0)
        #expect(r.frame(at:0).active)
        #expect(r.frame(at:0.05).lid>0.97)
        #expect(r.frame(at:0.16).lid<0.55 && r.frame(at:0.16).lid>0)
        #expect(!r.frame(at:0.12).dodging && r.frame(at:0.12).yaw==0)
        #expect(r.frame(at:0.23) == .rest)
    }
    @Test func completedClicksWithinWindowDodgeAwayFromLastEyeAndSettle(){
        for side in [PetEyeSide.left,.right] {
            var r=EyeTouchReflex();r.click(.left,at:0);r.click(.right,at:0.48)
            #expect(!r.frame(at:0.54).dodging)
            r.click(side,at:1.24)
            let pose=r.frame(at:1.46);let sign=side == .left ? 1.0 : -1.0
            #expect(pose.dodging && pose.yaw*sign>0.34 && pose.shift*sign>0.01)
            #expect(r.frame(at:1.32).lid>0.97 && pose.tuck>0)
            #expect(r.frame(at:2) == .rest)
        }
    }
    @Test func slowClicksDoNotStackAndRepeatsDoNotPinDodge(){
        var r=EyeTouchReflex()
        for t in [0.0,1.30,2.60,3.90] {r.click(.left,at:t);#expect(!r.frame(at:t+0.03).dodging)}
        r.click(.left,at:4.18);r.click(.right,at:4.52)
        let original=r.frame(at:4.77);r.click(.left,at:4.74);#expect(r.frame(at:4.77)==original)
        r.click(.left,at:5.53);#expect(r.frame(at:5.55) == .rest)
        r.click(.left,at:6.2);#expect(!r.frame(at:6.26).dodging && r.frame(at:6.26).lid>0.97)
    }
    @Test func cancellationDropsActionAndBurstHistory(){
        var r=EyeTouchReflex();r.click(.left,at:0);r.click(.left,at:0.4);r.cancel()
        #expect(r.frame(at:0.46) == .rest)
        r.click(.right,at:0.64);#expect(!r.frame(at:0.70).dodging)
    }
}
