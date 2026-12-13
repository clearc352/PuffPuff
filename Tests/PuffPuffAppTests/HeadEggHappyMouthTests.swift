import Testing
@testable import PuffPuffApp
import PuffPuffInteraction

struct HeadEggHappyMouthTests {
    @Test func softensPoutPartsLipsAndReturnsToLiveMouth() {
        let active = MouthPose(pout:0.51,opening:0.31,cheeks:0.13)
        for base in [MouthPose.rest, active] {
            for t in [0.0, 0.17, 0.51, 0.92, HeadRhythmTimeline.visualDuration, 9, .nan] {
                #expect(HeadEggHappyMouth.pose(base:base,elapsed:t) == base)
            }
            let start = HeadEggHappyMouth.pose(base:base,elapsed:1.24)
            let mid = HeadEggHappyMouth.pose(base:base,elapsed:1.76)
            #expect(mid.pout == 0 && mid.cheeks > 0.87 && mid.opening > 0.14 && mid.opening < 0.16)
            #expect(mid.opening-start.opening > 0.08 && start.cheeks >= 0.76)
            #expect(HeadEggHappyMouth.pose(base:base,elapsed:2.81).scaled(1).pout - base.pout < 0.001)
        }
    }
}
