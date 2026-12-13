import SceneKit
import simd
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

struct FinHighFivePickerTests {
    @Test func displacedNearSideIsTestedAtItsDisplayedNotRestPositionAndAgainstOccluders() throws {
        // Blade faces +X here. Its Y moves by the exact shader basis. Same scene
        // twice with and without an opaque, closer belly occluding the raised blade.
        let blade: [SIMD3<Float>] = [[0.065,-0.18,0.486],[0.065,-0.13,0.486],[0.065,-0.155,0.5]]
        let cover: [SIMD3<Float>] = [[0.18,-0.085,0.484],[0.18,-0.013,0.484],[0.18,-0.05,0.506]]
        let b = PickTriangle(a:0,b:1,c:2,belly:false), c = PickTriangle(a:3,b:4,c:5,belly:true)
        let naked = CompactPetPicker(vertices:blade,faces:[b])
        let covered = CompactPetPicker(vertices:blade+cover,faces:[c,b])
        let hand = FinPickPose(base:0,left:1,right:0)
        let tip = (blade[0]+blade[1]+blade[2]) / 3
        let patch = (hand.display(blade[0])+hand.display(blade[1])+hand.display(blade[2])) / 3
        let direction = SIMD3<Float>(-1,0,0)
        func shoot(_ p:SIMD3<Float>,_ picker: CompactPetPicker,_ pose:FinPickPose) -> CompactPetPicker.Hit? {
            picker.nearest(from:[2,p.y,p.z],direction:direction,finPose:pose)
        }
        #expect(shoot(tip,naked,.neutral) != nil)
        #expect(shoot(patch,naked,.neutral) == nil)
        #expect(shoot(tip,naked,hand) == nil)
        let hit = try #require(shoot(patch,naked,hand))
        #expect(simd_length(hit.restPoint-tip) < 0.00001)
        #expect(FinHighFiveSurface.side(at:hit.restPoint,camera:[2,0,0.4]) == .left)
        #expect(try #require(shoot(patch,covered,hand)).belly)
        // The other fin's accent must not move or grow this side at all.
        #expect(shoot(patch,naked,.init(base:0,left:0,right:1)) == nil)
    }

    @Test @MainActor func realUSDZNearExtensionHasUsablePixelsAtFortyAndFullSize() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scene = try SCNScene(url:root.appendingPathComponent("model/PufferRuntime.usdz"))
        var vs: [SIMD3<Float>] = [], fs: [PickTriangle] = []
        for name in ["Body","Belly"] {
            let node = try #require(scene.rootNode.childNode(withName:name,recursively:true))
            try CompactPetPicker.append(try #require(node.geometry),
                inModel:node.simdConvertTransform(matrix_identity_float4x4,to:scene.rootNode),belly:name=="Belly",vertices:&vs,faces:&fs)
        }
        let bvh = CompactPetPicker(vertices:vs,faces:fs)
        for s:Float in [-1,1] {
            let eye = SIMD3<Float>(1.16,0,0.36*s)
            let expected:PectoralSide = s == 1 ? .left : .right
            // Rays cross the *near* pectoral tip and its visible insertion. Sample
            // the same projected model with grids scaled for logical window size.
            let across = simd_normalize(SIMD3<Float>(-eye.z,0,eye.x))
            for scale:Float in [0.4,1] {
                var count = 0, rootCount = 0
                for i in -10...10 { for j in -8...8 {
                    let q = SIMD3<Float>(0.062,-0.12,0.428*s) + across * (Float(i)*0.006/scale)
                        + SIMD3<Float>(0,Float(j)*0.006/scale,0)
                    if let h = bvh.nearest(from:eye,direction:q-eye,finPose:.init(base:0.15,left:0,right:0)),
                       !h.belly, FinHighFiveSurface.side(at:h.restPoint,camera:eye)==expected {
                        count+=1
                        if abs(h.restPoint.z)<0.420 { rootCount+=1 }
                    }
                }}
                #expect(count>=10 && rootCount>=1)
            }
        }
    }
}
