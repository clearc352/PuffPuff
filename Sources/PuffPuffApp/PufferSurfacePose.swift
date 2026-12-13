import Foundation
import PuffPuffInteraction
import RealityKit

@MainActor
struct PufferSurfacePose {
    enum Kind {
        case body
        case belly

        fileprivate var targets: [Target] {
            switch self {
            case .body: [.relaxFace, .gazeLeft, .gazeRight, .lookL, .lookR, .lookU, .lookD, .finUp, .finDown, .playLeft, .playRight, .puffCheeks, .mouthPout, .mouthOpening]
            case .belly: [.pressBelly,.bellySkew]
            }
        }
    }

    enum Target: String {
        case relaxFace
        case gazeLeft
        case gazeRight
        case lookL, lookR, lookU, lookD
        case finUp
        case finDown
        case pressBelly, bellySkew, playLeft, playRight
        case puffCheeks
        case mouthPout
        case mouthOpening

        func weight(in pose: PetPose, mouth: MouthPose, look:SIMD2<Float> = .zero, play:PetPlayFrame = .rest) -> Float {
            switch self {
            case .relaxFace: Float(pose.eyelidClosure)
            case .gazeLeft: Float(max(0, -pose.gaze))
            case .gazeRight: Float(max(0, pose.gaze))
            case .lookL: max(0,-look.x)
            case .lookR: max(0,look.x)
            case .lookU: max(0,look.y)
            case .lookD: max(0,-look.y)
            case .finUp: Float(max(0, pose.finDeflection))
            case .finDown: Float(max(0, -pose.finDeflection))
            case .bellySkew:Float(play.belly.skew)
            case .playLeft:play.left
            case .playRight:play.right
            case .pressBelly: Float(pose.bellyCompression)
            case .puffCheeks: Float(max(pose.cheekPuff, mouth.cheeks))
            case .mouthPout: Float(mouth.pout)
            case .mouthOpening: Float(mouth.opening)
            }
        }

        // The authored fish faces +X. The measured eye centers are at Y 0.028 and Z ±0.21.
        func offset(at point: SIMD3<Float>) -> SIMD3<Float> {
            switch self {
            case .relaxFace:
                let eye = Self.eyeInfluence(at: point)
                let mouthDistance = simd_length(SIMD2(point.y + 0.065, point.z))
                let mouth =
                    Self.ramp(point.x, from: 0.32, to: 0.41)
                    * (1 - Self.ramp(mouthDistance, from: 0.026, to: 0.078))
                    // The Body and Belly share a border below Y -0.109. Keep the mouth pose above it.
                    * Self.ramp(point.y, from: -0.108, to: -0.086)
                let softerMouth = (0.003 - 0.37 * (point.y + 0.065)) * mouth
                return [-0.012 * eye, -0.94 * (point.y - 0.028) * eye + softerMouth, 0]
            case .lookL, .lookR:
                return [0,0,(self == .lookL ? PetEyePatch.maxX : -PetEyePatch.maxX)*PetEyePatch.influence(point)]
            case .lookU, .lookD:
                return [0,(self == .lookU ? PetEyePatch.maxY : -PetEyePatch.maxY)*PetEyePatch.influence(point),0]
            case .gazeLeft, .gazeRight:
                // Positive model Z appears on the left after the window's framing rotation.
                let direction: Float = self == .gazeLeft ? 1 : -1
                return [0, 0, 0.042 * direction * Self.eyeInfluence(at: point)]
            case .finUp, .finDown:
                let direction: Float = self == .finUp ? 1 : -1
                let sideFin =
                    Self.ramp(abs(point.z), from: 0.36, to: 0.49)
                    * (1 - Self.ramp(abs(point.y + 0.10), from: 0.095, to: 0.15))
                let tail = Self.ramp(-point.x, from: 0.34, to: 0.46)
                return [0, 0.11 * direction * sideFin, 0.10 * direction * tail]
            case .puffCheeks:
                // Keep the bulge on either side of the mouth, above the stitched belly seam and below the eyes.
                let radius = simd_length(SIMD2((point.y + 0.067) / 0.044, (abs(point.z) - 0.17) / 0.13))
                let weight = Self.ramp(point.x, from: 0.22, to: 0.32)
                    * (1 - Self.ramp(radius, from: 0.10, to: 1))
                    * Self.ramp(point.y, from: -0.107, to: -0.089)
                return [0.018 * weight, 0, (point.z < 0 ? -0.039 : 0.039) * weight]
            case .mouthPout: return MouthGeometry.offset(at: point, opening: false)
            case .mouthOpening: return MouthGeometry.offset(at: point, opening: true)
            case .bellySkew:return BellySquishSurface.skewOffset(at:point)
            case .playLeft, .playRight:
                let up=Target.finUp.offset(at:point)
                return [0, ((point.z>=0) == (self == .playLeft)) ? up.y:0, 0]
            case .pressBelly:
                // Recess only the front and taper to zero inside the stitched Body/Belly seam.
                let radius = simd_length(SIMD2((point.y + 0.23) / 0.095, point.z / 0.22))
                let center = 1 - Self.ramp(radius, from: 0.13, to: 1)
                return [-0.075 * center, 0, 0]
            }
        }

        private static func eyeInfluence(at point: SIMD3<Float>) -> Float {
            let distance = simd_length(SIMD2(point.y - 0.028, abs(point.z) - 0.21))
            let front = ramp(point.x, from: 0.30, to: 0.35)
            return front * (1 - ramp(distance, from: 0.082, to: 0.152))
        }

        private static func ramp(_ value: Float, from lower: Float, to upper: Float) -> Float {
            let progress = min(max((value - lower) / (upper - lower), 0), 1)
            return progress * progress * (3 - 2 * progress)
        }
    }

    private static let group = "PuffPuff"
    let kind: Kind
    private let entity: Entity
    private let targets: [Target]

    init(entity: Entity, kind: Kind) throws {
        guard var model = entity.components[ModelComponent.self] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.kind = kind
        self.entity = entity
        targets = kind.targets
        var contents = model.mesh.contents
        for var source in Array(contents.models) {
            for var part in Array(source.parts) {
                let positions = part.positions.elements
                for target in targets {
                    let offsets = positions.map(target.offset(at:))
                    part.setBlendShapeOffsets(named: target.rawValue, buffer: .init(offsets))
                }
                source.parts.update(part)
            }
            contents.models.update(source)
        }
        model.mesh = try MeshResource.generate(from: contents)
        entity.components.set(model)
        let mapping = BlendShapeWeightsMapping(blendShapeName: Self.group, weightNames: targets.map(\.rawValue))
        entity.components.set(BlendShapeWeightsComponent(weightsMapping: mapping))
    }

    func apply(_ pose: PetPose, mouth: MouthPose = .rest, eyeLook:SIMD2<Float> = .zero, play:PetPlayFrame = .rest) {
        guard var component = entity.components[BlendShapeWeightsComponent.self],
            var blend = component.weightSet[Self.group]
        else { return }

        for (index, target) in targets.enumerated() {
            blend.weights[index] = target.weight(in: pose, mouth: mouth, look:eyeLook,play:play)
        }
        component.weightSet.set(blend)
        entity.components.set(component)
    }
}

