import Foundation
import simd
import PuffPuffInteraction

/// Pose-only information; no desktop origin or scoring/haptic interface.
struct PetPlayFrame: Equatable {
    var belly = BellySquishPose.rest
    var fin = FinHighFiveFrame.neutral
    var nose = NoseTeaseFrame.neutral
    var eye = EyeTouchFrame.rest
    var skin = SkinContactFrame.rest
    var tickle = BellyTickleFrame.rest
    static let rest = Self()
    var left: Float { Float(fin.leftFin + tickle.left - nose.finFold - eye.tuck) }
    var right: Float { Float(fin.rightFin + tickle.right - nose.finFold - eye.tuck) }
    var roll: Float { Float(tickle.roll + fin.roll + nose.tilt + eye.roll) }
    var shift: SIMD3<Float> { [Float(nose.lateral*0.34+eye.shift), Float(nose.lift*0.34+eye.dip),0] }
}

extension BellyTickleFrame {
    /// Pivot about a captured *real* mesh point rather than letting the turning
    /// belly pull away from a stationary fingertip. Never substitutes a hit,
    /// changes the desktop window or grants input. Ease the pivot out on release.
    func anchorShift(_ pivot:SIMD3<Float>,rollAngle:Float,turn:simd_quatf,pitchAngle:Float,
                     visible:simd_quatf,scale:SIMD3<Float>,position:SIMD3<Float>,cameraZ:Float)->SIMD3<Float> {
        guard anchorWeight>0 else{return .zero}
        let target = anchorTarget(pivot, baseRoll: rollAngle - Float(roll), turn: turn,
                                  basePitch: pitchAngle - Float(pitch), scale: scale, position: position)
        return anchorShift(target: target, current: position + visible.act(pivot * scale), cameraZ: cameraZ)
    }

    func anchorTarget(_ pivot: SIMD3<Float>, baseRoll: Float, turn: simd_quatf, basePitch: Float,
                      scale: SIMD3<Float>, position: SIMD3<Float>) -> SIMD3<Float> {
        let base = simd_quatf(angle: baseRoll, axis: [0, 0, 1]) * turn
            * simd_quatf(angle: basePitch, axis: [1, 0, 0])
        return position + base.act(pivot * (scale / body(.neutral).axes)) - SIMD3(0, Float(lift), 0)
    }

    func anchorShift(target: SIMD3<Float>, current: SIMD3<Float>, cameraZ: Float) -> SIMD3<Float> {
        // Keep the point on its original screen ray. A full 3-D pin would pull the
        // growing fish away from the camera and visually cancel its inflation.
        let dz=(target.z-current.z)*0.45
        guard cameraZ-target.z>0.01 else{return .zero}
        let ratio=(cameraZ-current.z-dz)/(cameraZ-target.z)
        let correction=SIMD3<Float>(target.x*ratio-current.x,target.y*ratio-current.y,dz)
        return correction*Float(anchorWeight)
    }
}
