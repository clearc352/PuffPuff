import AppKit
import Testing
@testable import PuffPuffApp

struct PetRecoveryPlanTests {
    let limits=CGRect(x:0,y:0,width:600,height:500)
    let crown=[CGPoint(x:65,y:73),CGPoint(x:80,y:80),CGPoint(x:90,y:75)]
    @Test func nearestUncoveredCrownIsOnSameDisplay() throws {
        let start=CGPoint(x:420,y:40),box=CGRect(x:448,y:90,width:100,height:85)
        let dest=try #require(PetRecoveryPlan.origin(from:start,limits:limits,crown:crown,above:[box]))
        #expect(hypot(dest.x-start.x,dest.y-start.y)<160)
        #expect(dest.x>=limits.minX && dest.x<=limits.maxX && dest.y>=limits.minY && dest.y<=limits.maxY)
        #expect(crown.allSatisfy{!box.insetBy(dx:-12,dy:-12).contains(CGPoint(x:dest.x+$0.x,y:dest.y+$0.y))})
    }
    @Test func noSafePlaceIsReportedNotGuessed() {
        #expect(PetRecoveryPlan.origin(from:.zero,limits:limits,crown:crown,above:[.init(x:-1e4,y:-1e4,width:2e4,height:2e4)])==nil)
        #expect(PetRecoveryPlan.origin(from:.zero,limits:limits,crown:[],above:[])==nil)
    }
}
