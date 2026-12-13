import Foundation
import PuffPuffInteraction

/// Keep the native upturned corners on arrival. Only during the exhale, soften their
/// width a little and part the lips. Restore the *live* idle mouth rather than a fixed one.
enum HeadEggExhaleMouth {
    static func pose(base: MouthPose, elapsed t: Double) -> MouthPose {
        let w = HeadEggExhaleFace.weight(elapsed:t)
        guard w > 0 else { return base }
        let air = HeadEggExhaleFace.breath(elapsed:t)
        return MouthPose(pout: base.pout+(0.22*air-base.pout)*w,
                         opening: base.opening+(0.045+0.32*air-base.opening)*w,
                         cheeks: base.cheeks*(1-w)) // the face, not the jaw, releases the cheeks
    }
}
