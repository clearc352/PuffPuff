import simd
import Testing

@testable import PuffPuffApp

struct PoutRefinementTests {
    @Test func oneSoftCrestHasVisibleDwellWithoutAStaticHoldOrASecondPucker() {
        let frames = (0...240).map { PoutRefinement.expression(progress: Double($0) / 240) }
        let lip = frames.map(\.pout)
        let crest = lip.indices.max(by: { lip[$0] < lip[$1] })!
        #expect((85...130).contains(crest))
        #expect(lip[crest] > 0.96 && lip[crest] <= 1)
        #expect(lip.filter { $0 > 0.84 }.count > 50)
        #expect(zip(lip[..<crest], lip[1...crest]).allSatisfy { $0 < $1 })
        #expect(zip(lip[crest..<240], lip[(crest + 1)...240]).allSatisfy { $0 > $1 })
        #expect(frames.first == .rest && frames.last == .rest)
        #expect(lip[1] < 0.0001 && lip[239] < 0.0001)
    }

    @Test func apertureAndCheeksDoNotRiseAndFallInLockstepWithProjectedLips() {
        let early = PoutRefinement.expression(progress: 0.205)
        let crest = PoutRefinement.expression(progress: 0.44)
        let trailing = PoutRefinement.expression(progress: 0.69)
        #expect(early.opening > 0.10 && early.pout < crest.pout)
        #expect(crest.opening < 0.012 && trailing.opening > 0.085 && trailing.pout < crest.pout)
        let frames = (0...200).map { PoutRefinement.expression(progress: Double($0) / 200) }
        #expect(frames.allSatisfy { $0.opening <= 0.12 && $0.cheeks <= 0.11 })
        #expect(frames[68].cheeks > frames[110].cheeks)
        #expect(PoutRefinement.expression(progress: .nan) == .rest)
    }

    @Test func lipRimProjectsAheadOfCornersAndCavityWithoutMovingTheBellyOrEyes() {
        let rim = PoutRefinement.offset(at: [0.455, -0.059, 0.004])
        let corner = PoutRefinement.offset(at: [0.455, -0.059, 0.054])
        let cavity = PoutRefinement.offset(at: [0.418, -0.059, 0.004])
        #expect(rim.x > corner.x + 0.009 && rim.x > cavity.x + 0.010)
        #expect(cavity.x > 0 && corner.z < -0.015 && abs(rim.z) < 0.0001)
        #expect(PoutRefinement.offset(at: [0.43, -0.109, 0.004]) == .zero)
        #expect(PoutRefinement.offset(at: [0.42, 0.028, 0.21]) == .zero)
    }
}
