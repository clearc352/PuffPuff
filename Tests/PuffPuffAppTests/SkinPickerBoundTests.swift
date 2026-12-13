import SceneKit
import simd
import Testing
@testable import PuffPuffApp

struct SkinPickerBoundTests {
    @Test @MainActor func tightSignedBoundsMatchIndependentlyWarpedRealMesh() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scene=try SCNScene(url:root.appendingPathComponent("model/PufferRuntime.usdz"))
        var vs:[SIMD3<Float>]=[],fs:[PickTriangle]=[]
        for name in ["Body","Belly"] {
            let n=try #require(scene.rootNode.childNode(withName:name,recursively:true))
            try CompactPetPicker.append(try #require(n.geometry),inModel:n.simdConvertTransform(matrix_identity_float4x4,to:scene.rootNode),belly:name=="Belly",vertices:&vs,faces:&fs)
        }
        let candidate=CompactPetPicker(vertices:vs,faces:fs)
        var samples=0,hits=0
        for side:Float in [-1,1] {
            let eye=SIMD3<Float>(1.16,0.03,side*0.42)
            let center=try #require(candidate.nearest(from:eye,direction:SIMD3<Float>(0.12,-0.18,0.14*side)-eye)).restPoint
            for depth:Float in [-0.17,0.35,0.81] {
                let skin=SkinContactFrame(center:center,depth:depth)
                let exact=CompactPetPicker(vertices:vs.map{$0+skin.displacement(at:$0)},faces:fs)
                for i in -26...26 {for j in -22...22 {
                    let dir=SIMD3<Float>(0.06,Float(i)*0.017,Float(j)*0.023)-eye
                    let a=candidate.nearest(from:eye,direction:dir,skin:skin)
                    let b=exact.nearest(from:eye,direction:dir)
                    #expect(a?.belly == b?.belly)
                    #expect((candidate.nearest(from:eye,direction:dir,skin:skin,anySurface:true) != nil) == (b != nil))
                    if let a,let b {#expect(abs(a.t-b.t)<0.00003);hits+=1}
                    samples+=1
                }}
            }
        }
        print("SKIN-PICK exact deformed mesh vs optimized",samples,"rays;",hits,"nearest material/depth hits")
    }
}
