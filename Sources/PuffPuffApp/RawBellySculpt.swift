import simd
import PuffPuffInteraction

/// A coherent, unpressed stroke drives exactly the click's two-material skin field.
/// Its amplitude follows qualified travel instead of trackpad force; no extra timer,
/// mesh allocation, haptic event, or contribution from the legacy belly-only field.
enum RawBellySculpt {
    static func field(native:SkinContactFrame,belly:BellySquishPose,raw:Bool)->SkinContactFrame {
        guard native == .rest else{return native}
        guard raw, abs(belly.compression)>0.00001 else{return .rest}
        let c=SIMD3<Float>(belly.surfacePoint)
        guard c.x.isFinite && c.y.isFinite && c.z.isFinite else{return .rest}
        // Linear across zero: the existing 20% single overshoot is preserved on release.
        return .init(center:c,depth:Float(belly.compression*1.12))
    }
}
