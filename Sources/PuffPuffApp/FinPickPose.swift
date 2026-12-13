import simd

/// The uniforms already applied to the displayed body's fin Y and tail Z field.
struct FinPickPose: Equatable {
    let base: Float
    let left: Float
    let right: Float
    static let neutral = Self(base: 0, left: 0, right: 0)

    func display(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let d = PufferSurfacePose.Target.finUp.offset(at: p)
        return p + SIMD3(0, d.y * (base + (p.z >= 0 ? left : right)), d.z * base)
    }

    /// Bound each visited prebuilt rest-space BVH node conservatively, without
    /// constructing per-frame pick meshes or spending memory on a second BVH.
    func expand(lo: inout SIMD3<Float>, hi: inout SIMD3<Float>) {
        var low: Float = 0, high: Float = 0
        if hi.z > 0.36 { low = min(low, base + left); high = max(high, base + left) }
        if lo.z < -0.36 { low = min(low, base + right); high = max(high, base + right) }
        lo.y += low * 0.111; hi.y += high * 0.111
        if lo.x < -0.34 {
            lo.z += min(0, base) * 0.101; hi.z += max(0, base) * 0.101
        }
    }

    func needsDeformation(from eye: SIMD3<Float>, inverseDirection inv: SIMD3<Float>) -> Bool {
        guard self != .neutral, base.isFinite, left.isFinite, right.isFinite else { return false }
        // Covers the measured swept fins, their roots and a guard strip. Motion
        // of tail/other body triangles is accounted for when comparing occluders.
        for side: Float in [-1, 1] {
            let v = base + (side > 0 ? left : right)
            let lo = SIMD3<Float>(-0.01, -0.240 + min(0, v)*0.111, side > 0 ? 0.35 : -0.51)
            let hi = SIMD3<Float>( 0.13,  0.015 + max(0, v)*0.111, side > 0 ? 0.51 : -0.35)
            let a = (lo - eye) * inv, b = (hi - eye) * inv
            let n = simd_min(a,b), f = simd_max(a,b)
            if max(0,n.x,n.y,n.z) <= min(f.x,f.y,f.z) { return true }
        }
        return false
    }
}
