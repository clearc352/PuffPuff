import Testing
@testable import PuffPuffApp

struct HeadEggExhaleMouthTests {
    @Test func smileBecomesOneBriefBreathAndReturnsToLiveMouth() {
        for base in [MouthPose.rest,MouthPose(pout:0.49,opening:0.33,cheeks:0.18)] {
            for t in [-1.0,0,0.17,0.51,0.90,2.82,3.0,.nan] {
                #expect(HeadEggExhaleMouth.pose(base:base,elapsed:t)==base)
            }
            let smile=HeadEggExhaleMouth.pose(base:base,elapsed:1.75)
            let release=HeadEggExhaleMouth.pose(base:base,elapsed:2.25)
            #expect(smile.pout==0 && abs(smile.opening-0.045)<0.00001)
            #expect(release.pout > 0.20 && release.pout < 0.24 && release.opening > 0.35 && release.opening < 0.39)
            var prior=base
            for k in 0...2820 {
                let p=HeadEggExhaleMouth.pose(base:base,elapsed:Double(k)/1000)
                #expect(abs(p.pout-prior.pout)<0.005 && abs(p.opening-prior.opening)<0.005)
                prior=p
            }
        }
    }
}
