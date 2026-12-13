import Foundation
import XCTest
@testable import PuffPuffApp
final class PetDoublePressTests:XCTestCase {
    let p=CGPoint(x:22,y:33), q=CGPoint(x:27,y:33)
    func testRequiresCompletedOwnedTapAndSystemClickCount(){
        var g=PetDoublePress();g.begin(p,at:0,count:2,interval:0.5);XCTAssertFalse(g.track(q));g.finish(q,eligible:true)
        g.begin(p,at:0.2,count:2,interval:0.5);XCTAssertFalse(g.candidate);g.finish(p,eligible:true)
        g.begin(p,at:0.3,count:1,interval:0.5);XCTAssertFalse(g.candidate);g.finish(p,eligible:true)
        g.begin(p,at:0.4,count:2,interval:0.5);XCTAssertTrue(g.candidate);XCTAssertFalse(g.track(CGPoint(x:26,y:33)));XCTAssertTrue(g.track(q))
    }
    func testInvalidUpsTimeAndDistanceDoNotAuthorize(){
        for (time,start,valid) in [(1.0,p,true),(0.2,CGPoint(x:34,y:33),true),(0.2,p,false)]{
            var g=PetDoublePress();g.begin(p,at:0,count:1,interval:0.5);g.finish(p,eligible:valid)
            g.begin(start,at:time,count:2,interval:0.5);XCTAssertFalse(g.candidate)
        }
    }
    func testUnmovedRapidTapsRemainAvailableAndResetDropsHistory(){
        var g=PetDoublePress();for i in 0..<3 {g.begin(p,at:Double(i)*0.12,count:i+1,interval:0.5);XCTAssertFalse(g.track(p));g.finish(p,eligible:true)}
        g.reset();g.begin(p,at:0.44,count:2,interval:0.5);XCTAssertFalse(g.candidate)
    }
    func testMeshTipDoesNotRequireEightOtherHits() {
        for x:CGFloat in [-100.75, -4.0, 0.0, 10.5, 201.99] {
            for y:CGFloat in [-95.4, -0.5, 0.0, 33.5, 61.75] {
                let tip = CGPoint(x:x, y:y)
                let rect = PetGripAperture.frame(at:tip) { $0 == tip }
                XCTAssertEqual(rect, CGRect(x:floor(x), y:ceil(y)-1, width:1, height:2))
                XCTAssertTrue(rect?.contains(tip) == true)
                XCTAssertNil(PetGripAperture.frame(at:tip) { $0 != tip })
                XCTAssertEqual(PetGripAperture.frame(at:tip) { _ in true }?.size, CGSize(width:12,height:12))
            }
        }
    }

    func testOnlyOwnedSecondDownSurvivesAnAnimatedEdgeLeavingAnchor() {
        var gesture = PetDoublePress()
        gesture.begin(p, at:0, count:1, interval:0.5)
        XCTAssertFalse(gesture.retainsAnchor(clear:true, onSurface:false))
        gesture.finish(p, eligible:true)
        gesture.begin(p, at:0.12, count:2, interval:0.5)
        XCTAssertTrue(gesture.retainsAnchor(clear:true, onSurface:false))
        XCTAssertFalse(gesture.retainsAnchor(clear:false, onSurface:true))
        XCTAssertTrue(gesture.track(q))
        gesture.reset()
        XCTAssertFalse(gesture.retainsAnchor(clear:true, onSurface:true))
    }
}
