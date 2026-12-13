import AppKit
import SceneKit
import PuffPuffInteraction
import simd

/// A live 3D renderer for this one fixed studio setup. It draws the original indexed
/// USDZ surface, not an atlas of screen poses. The motion owner remains the app controller.
@MainActor
final class CompactPetScene {
    static let fieldOfView: CGFloat = 60
    private static let cameraZ: Float = 0.52
    let view: SCNView
    private let scene = SCNScene()
    private let root = SCNNode()
    private let frame = SCNNode()
    // One CPU pick index covers the two original rest surfaces. The old
    // renderer likewise picked undeformed Body/Belly triangles at the displayed root pose.
    private var picker: CompactPetPicker?
    private var worldToModel = matrix_identity_float4x4
    private let restYaw: Float
    private let extent: Float
    private var bodyGeometry: SCNGeometry?
    private var bellyNode: SCNNode?
    private var bellyMidX: Float = 0
    private var bellyHalfWidth: Float = 1
    private var lastFace: SIMD4<Float> = .zero
    private var eyeGeometryReady=true
    private var lastLook=SIMD2<Float>.zero
    private var lastPlay=PetPlayFrame.rest
    private var lastMouth: SIMD4<Float> = .zero

    init(size: CGSize, extent: Float, restingYaw: Float, asset: URL) throws {
        self.extent = extent
        restYaw = restingYaw
        view = SCNView(frame: CGRect(origin: .zero, size: size), options: nil)
        guard view.renderingAPI == .metal else { throw CocoaError(.featureUnsupported) }
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel("PuffPuff pufferfish")
        // No second animation clock. Pose publications invalidate the view, which can
        // then skip duplicate, hidden and paused frames.
        view.rendersContinuously = false
        view.isPlaying = false
        scene.background.contents = NSColor.clear
        let camera = SCNNode(), lens = SCNCamera()
        lens.fieldOfView = Self.fieldOfView
        lens.projectionDirection = .vertical
        lens.zNear = 0.01
        lens.zFar = 10
        camera.camera = lens
        camera.simdPosition = [0, 0, Self.cameraZ]
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(root)
        root.addChildNode(frame)
        view.scene = scene
        view.pointOfView = camera
        try install(asset: asset)
    }

    private func install(asset: URL) throws {
        let loaded = try SCNScene(url: asset, options: [.checkConsistency: false])
        let model = SCNNode()
        for child in loaded.rootNode.childNodes { model.addChildNode(child) }
        frame.addChildNode(model)
        let bb = model.boundingBox
        let low = SIMD3<Float>(bb.min), high = SIMD3<Float>(bb.max), size = high - low
        let maximum = max(size.x, size.y, size.z)
        guard maximum.isFinite, maximum > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let front = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        let turn = simd_quatf(angle: restYaw, axis: [0, 1, 0]) * front
        let scale = extent / maximum
        frame.simdScale = SIMD3(repeating: scale)
        frame.simdOrientation = turn
        frame.simdPosition = turn.act(-(low + high) * 0.5 * scale)
        worldToModel = simd_inverse(frame.simdTransform)
        var vertices: [SIMD3<Float>] = [], faces: [PickTriangle] = []
        for name in ["Body", "Belly"] {
            guard let node = model.childNode(withName: name, recursively: true), let geometry = node.geometry else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try CompactPetPicker.append(geometry, inModel: node.simdConvertTransform(matrix_identity_float4x4, to: model),
                belly: name == "Belly", vertices: &vertices, faces: &faces)
            node.geometry = try CompactPetSurface.prepare(geometry, belly: name == "Belly")
            if name == "Body" { bodyGeometry = node.geometry }
            else {
                bellyNode = node
                let bb = geometry.boundingBox
                var lo = Float.infinity, hi = -Float.infinity
                for x in [bb.min.x, bb.max.x] { for y in [bb.min.y, bb.max.y] { for z in [bb.min.z, bb.max.z] {
                    let xx = node.simdConvertPosition([Float(x), Float(y), Float(z)], to: root).x
                    lo = min(lo, xx); hi = max(hi, xx)
                }}}
                guard hi > lo else { throw CocoaError(.fileReadCorruptFile) }
                bellyMidX = (lo + hi) / 2
                bellyHalfWidth = (hi - lo) / 2
            }
        }
        picker = CompactPetPicker(vertices: vertices, faces: faces)
    }

    func apply(_ pose: PetPose, heading: Double, hoverX: Double, mouth: MouthPose, modelScale: Double = 1, exhale: ExhaleBodyFrame = .neutral, eyeLook:SIMD2<Float> = .zero, play:PetPlayFrame = .rest) {
        eyeGeometryReady = modelScale <= 1.025 && abs(exhale.somersault)<0.001
        let lean = Float(pose.lean), depth = Float(pose.bellyCompression), gaze = Float(pose.gaze)
        let bodyDepth = depth - 0.82*Float(play.belly.compression)
        let roll = simd_quatf(angle: -.pi / 24 * lean + play.roll, axis: [0, 0, 1])
        let turn = simd_quatf(angle: Float(heading) + .pi / 20 * gaze, axis: [0, 1, 0])
        root.simdOrientation = roll * turn * simd_quatf(angle: .pi / 38 * bodyDepth + exhale.pitch, axis: [1, 0, 0])
        if exhale.somersault != 0 { root.simdOrientation *= exhale.localTurn(restingYaw: restYaw) }
        root.simdScale = exhale.axes * SIMD3(repeating: Float(modelScale) * (1 + Float(pose.breathing) * 0.011))
        root.simdPosition = [Float(hoverX) + 0.006 * lean + exhale.lateral, 0.002 * Float(pose.attention) + exhale.height + exhale.railLift, -0.007 * bodyDepth] + play.shift
        if let picker, play.tickle.anchor != nil || play.tickle.isRevealing {
            frameBelly(play, picker: picker, turn: turn, roll: -.pi / 24 * lean + play.roll,
                       pitch: .pi / 38 * bodyDepth + exhale.pitch, deflection: pose.finDeflection)
        }
        worldToModel = simd_inverse(root.simdTransform * frame.simdTransform)
        let face = SIMD4<Float>(Float(pose.eyelidClosure), gaze, Float(pose.finDeflection), Float(max(pose.cheekPuff, mouth.cheeks)))
        let jaw = SIMD4<Float>(Float(mouth.pout), Float(mouth.opening), depth-Float(play.belly.compression), Float(play.belly.skew))
        let skin=play.skin
        if skin != lastPlay.skin {
            let p=skin.center
            let value=NSValue(scnVector4:SCNVector4(p.x,p.y,p.z,skin.depth))
            bodyGeometry?.setValue(value,forKey:"puffSkinContact");bellyNode?.geometry?.setValue(value,forKey:"puffSkinContact")
        }
        // Never stack the raw/local belly dent on top of the native all-skin dent.
        let touch=skin != .rest ? BellySquishPose.rest:play.belly
        let oldTouch=lastPlay.skin != .rest ? BellySquishPose.rest:lastPlay.belly
        if touch.compression != oldTouch.compression || touch.surfacePoint != oldTouch.surfacePoint {
            let c=SIMD3<Float>(touch.surfacePoint)
            bellyNode?.geometry?.setValue(NSValue(scnVector4:SCNVector4(c.x,c.y,c.z,Float(touch.compression))),forKey:"puffBellyContact")
        }
        if play.left != lastPlay.left || play.right != lastPlay.right {
            bodyGeometry?.setValue(NSValue(scnVector4:SCNVector4(play.left,play.right,0,0)),forKey:"puffPlay")
        }
        lastPlay=play
        if lastLook != eyeLook {
            bodyGeometry?.setValue(NSValue(scnVector4: SCNVector4(0-PetEyePatch.maxX*eyeLook.x,PetEyePatch.maxY*eyeLook.y,0,0)),forKey:"puffEye")
            lastLook=eyeLook
        }
        if face != lastFace {
            bodyGeometry?.setValue(NSValue(scnVector4: SCNVector4(face)), forKey: "puffFace")
            lastFace = face
        }
        if jaw != lastMouth {
            let value = NSValue(scnVector4: SCNVector4(jaw))
            if jaw.x != lastMouth.x || jaw.y != lastMouth.y { bodyGeometry?.setValue(value, forKey: "puffMouth") }
            if jaw.z != lastMouth.z || jaw.w != lastMouth.w { bellyNode?.geometry?.setValue(value, forKey: "puffMouth") }
            lastMouth = jaw
        }
        view.needsDisplay = true
    }

    /// Keep the original panel, camera and idle framing. Both picking and
    /// projection will see the final pose, not the out-of-bounds intermediate one.
    private func frameBelly(_ play: PetPlayFrame, picker: CompactPetPicker, turn: simd_quatf,
                            roll: Float, pitch: Float, deflection: Double) {
        let offer = play.tickle, weight = offer.anchorWeight
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let tangent = tan(Float(Self.fieldOfView) * .pi / 360)
        if let anchor = offer.anchor, weight > 0 {
            let p = frame.simdTransform * SIMD4<Float>(anchor, 1)
            let pivot = SIMD3(p.x, p.y, p.z)
            let baseRoll = roll - Float(offer.roll), basePitch = pitch - Float(offer.pitch)
            let target = offer.anchorTarget(pivot, baseRoll: baseRoll, turn: turn, basePitch: basePitch,
                                            scale: root.simdScale, position: root.simdPosition)
            // A low or outboard grip can pivot the opposite flank below the
            // window. Merely lifting the whole fish then drops the live touch.
            // Ease the *offer* in the outer half of the view, not the earned
            // flip. Fade the limit with the same weight as the anchor.
            let ray = SIMD2(target.x, target.y) / max(0.01, Self.cameraZ - target.z)
            let side = min(1, max(-1, Float(offer.roll) / 0.045))
            let reach = max(ray.x * side * 1.5, -ray.y) / tangent
            let u = min(1, max(0, (reach - 0.5) / 0.25))
            let soften = 0.85 * u * u * (3 - 2 * u) * Float(weight)
            if soften > 0 {
                let limitedRoll = roll - min(0.5, max(-0.5, Float(offer.roll))) * soften
                let limitedPitch = pitch - Float(offer.pitch) * soften
                root.simdOrientation = simd_quatf(angle: limitedRoll, axis: [0, 0, 1]) * turn
                    * simd_quatf(angle: limitedPitch, axis: [1, 0, 0])
            }
            let current = root.simdPosition + root.simdOrientation.act(pivot * root.simdScale)
            root.simdPosition += offer.anchorShift(target: target, current: current, cameraZ: Self.cameraZ)
        }
        // Reserve 2.1% per edge for skin/face shader motion and antialiasing.
        // BellySquishSession's reversible tail displacement is ±0.40 of a kick.
        let slopes = SIMD2<Float>(Float(size.width / size.height), 1) * (tangent * 0.958)
        let fins = FinPickPose(base: Float(deflection - play.belly.tail * weight), left: play.left, right: play.right)
        let fit = picker.bellyAdjustment(modelToWorld: root.simdTransform * frame.simdTransform,
                                        cameraZ: Self.cameraZ, slopes: slopes, fins: fins, slack: 0.40 * Float(weight))
        if fit != .zero { root.simdPosition += fit }
    }

    /// Perspective project the authored snout with the exact transform used for the visible mesh.
    var snoutPoint: CGPoint? {
        let p=simd_inverse(worldToModel)*SIMD4<Float>(NoseTeasePatch.anchor,1)
        let dz=Self.cameraZ-p.z
        guard dz>0.01 else{return nil}
        let b=view.bounds, focal=Float(b.height)/(2*tan(Float(Self.fieldOfView)*Float.pi/360))
        return CGPoint(x:b.midX+CGFloat(p.x*focal/dz), y:b.midY+CGFloat(p.y*focal/dz)*(view.isFlipped ? -1:1))
    }

    func hit(_ point: CGPoint) -> PetSurfaceHit {
        var unused: SIMD3<Float>?
        return hit(point, bellyPoint:&unused)
    }
    func hit(_ point: CGPoint, bellyPoint: inout SIMD3<Float>?, withoutSkin:Bool=false, anySurface:Bool=false) -> PetSurfaceHit {
        bellyPoint=nil
        let bounds = view.bounds
        guard let picker, bounds.height > 0, bounds.contains(point) else { return .empty }
        let factor = 2 * tan(Float(Self.fieldOfView) * .pi / 360) / Float(bounds.height)
        let dx = Float(point.x - bounds.midX) * factor
        let dy = Float(point.y - bounds.midY) * factor * (view.isFlipped ? -1 : 1)
        // Work in the *published* pose's coordinates, not SceneKit's asynchronously
        // presented transform. Compare body and belly along the same ray so the back
        // and side fins cannot register as a front belly.
        let start = worldToModel * SIMD4<Float>(0, 0, Self.cameraZ, 1)
        let end = worldToModel * SIMD4<Float>(3 * dx, 3 * dy, Self.cameraZ - 3, 1)
        let origin = SIMD3<Float>(start.x,start.y,start.z)
        let delta = SIMD3<Float>(end.x,end.y,end.z) - origin
        guard let hit = picker.nearest(from: origin, direction: delta, finPose: FinPickPose(base:lastFace.z,left:lastPlay.left,right:lastPlay.right),skin:withoutSkin ? .rest:lastPlay.skin,anySurface:anySurface) else { return .empty }
        if anySurface {return .other} // Identical boolean silhouette; actual pointer classification always uses its nearest triangle.
        let local = origin + hit.t * delta
        bellyPoint=hit.restPoint // Legacy name: now the nearest real triangle on either material.
        guard hit.belly else {
            let p=hit.restPoint
            let original=PetSurfaceHit.body(p, canSeeFront:origin.x>p.x,gaze:lastFace.y,closure:lastFace.x,look:lastLook,eyeEligible:eyeGeometryReady)
            guard original == .other else{return original}
            if let side=FinHighFiveSurface.side(at:p,camera:origin){return .fin(side)}
            return origin.x>p.x && NoseTeasePatch.contains(p) ? .snout:.other
        }
        let x = (frame.simdTransform * SIMD4<Float>(local, 1)).x
        return .belly(Double(max(-1, min(1, (x - bellyMidX) / bellyHalfWidth))))
    }
}


