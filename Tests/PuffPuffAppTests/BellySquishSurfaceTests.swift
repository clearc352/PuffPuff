import PuffPuffInteraction
import Testing
@testable import PuffPuffApp

@Suite struct BellySquishSurfaceTests {
    @Test func oppositeFlanksHaveDifferentIndentDepthAndSharedSeamDoesNotMove() {
        let right = BellySquishSurface.skewOffset(at: [0.4, -0.23, -0.09])
        let left = BellySquishSurface.skewOffset(at: [0.4, -0.23, 0.09])
        #expect(right.x < -0.01 && left.x > 0.01)
        #expect(abs(right.x + left.x) < 0.0001)
        #expect(right.z < 0 && left.z < 0)
        #expect(BellySquishSurface.skewOffset(at: [0.38, -0.11, 0]) == .zero)
        #expect(BellySquishSurface.skewOffset(at: [0.20, -0.23, 0.26]) == .zero)
    }

    @Test func idleFaceAndBodyRemainUnchangedOutsideTheResponse() {
        let pose = PetPose(lean: 0.03, finDeflection: -0.4, breathing: 0.28)
        let mouth = MouthPose(pout: 0.51, opening: 0.17, cheeks: 0.61)
        #expect(BellySquishPose.rest.blending(into: pose) == pose)
        #expect(BellySquishSurface.mouth(.rest, over: mouth) == mouth)
    }
}
