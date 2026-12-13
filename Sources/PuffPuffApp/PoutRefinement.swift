import simd

/// A quiet, pursed breath: the rim gathers first, then the centre extends a little farther.
/// Reuses the existing lip, opening and cheek weights; no clock, RNG or body channels.
enum PoutRefinement {
    static func expression(progress p: Double) -> MouthPose {
        guard p > 0, p < 1 else { return .rest }
        // Overlapping arcs produce one broad, still-moving crest, not a held keyframe or a second kiss.
        let gather = arc(p, 0, 0.39, 0.94)
        let settle = arc(p, 0.075, 0.54, 1)
        let pout = 0.68 * gather + 0.32 * settle
        // The small early parting and the later yielding of the rim are deliberately off the main crest.
        // The mouth never rounds into the much larger opening used for a blown breath.
        let opening = 0.11 * arc(p, 0.015, 0.205, 0.47) + 0.095 * arc(p, 0.46, 0.69, 1)
        return MouthPose(pout: pout, opening: opening, cheeks: 0.10 * arc(p, 0.055, 0.34, 0.80))
    }

    static func offset(at point: SIMD3<Float>) -> SIMD3<Float> {
        let y = point.y + 0.059
        let z = point.z - 0.004
        let radius = simd_length(SIMD2(y / 0.066, z / 0.081))
        let mask = ramp(point.x, 0.355, 0.405) * (1 - ramp(radius, 0.69, 1.34))
            * ramp(point.y, -0.108, -0.091)
        guard mask > 0 else { return .zero }

        // The outer corners gather toward the middle without sliding as far forward as the
        // middle of the lip. The textured inner mouth follows, but does not protrude through it.
        let corner = ramp(abs(z), 0.017, 0.064)
        let rim = ramp(point.x, 0.413, 0.452)
        let forward: Float = (0.030 + 0.015 * rim + 0.005 * (1 - corner)) * (1 - 0.28 * corner)
        let lift: Float = 0.0016 * (1 - corner) - 0.0016 * corner
        return SIMD3(forward, lift - (0.52 + 0.035 * corner) * y, -(0.53 + 0.06 * corner) * z) * mask
    }

    // Minimum-jerk rise and fall; ends meet with zero speed/acceleration rather than a hard stop.
    private static func arc(_ p: Double, _ start: Double, _ peak: Double, _ end: Double) -> Double {
        guard p > start, p < end else { return 0 }
        let t = p < peak ? (p - start) / (peak - start) : (end - p) / (end - peak)
        return t * t * t * (10 + t * (6 * t - 15))
    }

    private static func ramp(_ x: Float, _ a: Float, _ b: Float) -> Float {
        let p = min(1, max(0, (x - a) / (b - a)))
        return p * p * (3 - 2 * p)
    }
}
