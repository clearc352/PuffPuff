import Foundation
import PuffPuffInteraction

/// The asset already has upturned mouth corners. Keep them broad: the existing
/// idle pout would purse them. Part the lips slightly during the cheek squeeze.
enum HeadEggHappyMouth {
    static func pose(base: MouthPose, elapsed t: Double) -> MouthPose {
        let w = HeadEggHappyFace.weight(elapsed: t)
        guard w > 0 else { return base }
        let q = (t - 1.45) / 0.62
        let giggle = q > 0 && q < 1 ? pow(sin(.pi * q), 2) : 0.0
        return MouthPose(
            pout: base.pout * (1-w),
            opening: base.opening + (0.065 + 0.085 * giggle - base.opening) * w,
            cheeks: base.cheeks + (max(base.cheeks, 0.77 + 0.11 * giggle) - base.cheeks) * w)
    }
}
