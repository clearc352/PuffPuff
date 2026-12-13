import Foundation
import SceneKit
import simd
import PuffPuffInteraction

/// The authored body needs only 13 scalar offsets per vertex: left/right gaze and up/down
/// fins are signed pairs. Store fields once in seven 2-float attributes, alongside the
/// original UV at index 0. One immutable buffer is shared by the seven attribute views.
struct CompactBodyField {
    var eye: SIMD2<Float>
    var gazeFin: SIMD2<Float>
    var finCheek: SIMD2<Float>
    var cheekPout: SIMD2<Float>
    var poutYZ: SIMD2<Float>
    var openXY: SIMD2<Float>
    var openZ: SIMD2<Float>

    init(_ p: SIMD3<Float>) {
        let eye = PufferSurfacePose.Target.relaxFace.offset(at: p)
        let gaze = PufferSurfacePose.Target.gazeRight.offset(at: p)
        let fin = PufferSurfacePose.Target.finUp.offset(at: p)
        let cheek = PufferSurfacePose.Target.puffCheeks.offset(at: p)
        let pout = MouthGeometry.offset(at: p, opening: false)
        let opening = MouthGeometry.offset(at: p, opening: true)
        self.eye = [eye.x, eye.y]
        gazeFin = [gaze.z, fin.y]
        finCheek = [fin.z, cheek.x]
        cheekPout = [cheek.z, pout.x]
        poutYZ = [pout.y, pout.z]
        openXY = [opening.x, opening.y]
        openZ = [opening.z, PetEyePatch.influence(p)]
    }
}

enum CompactPetSurface {
    private static func attributes<T>(
        positions s: SCNGeometrySource, channels: Int, field: (SIMD3<Float>) -> T
    ) throws -> [SCNGeometrySource] {
        guard s.usesFloatComponents, s.componentsPerVector == 3, s.bytesPerComponent == 4,
            (1...2_000_000).contains(s.vectorCount), s.dataStride >= 12, s.dataOffset >= 0,
            channels * MemoryLayout<SIMD2<Float>>.stride == MemoryLayout<T>.stride
        else { throw CocoaError(.fileReadCorruptFile) }
        let input = s.data
        guard input.count >= s.dataOffset + (s.vectorCount - 1) * s.dataStride + 12 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var fields = [T]()
        fields.reserveCapacity(s.vectorCount)
        input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<s.vectorCount {
                let j = s.dataOffset + i * s.dataStride
                let point = SIMD3<Float>(raw.loadUnaligned(fromByteOffset: j, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: j + 4, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: j + 8, as: Float.self))
                fields.append(field(point))
            }
        }
        let storage = fields.withUnsafeBytes { Data($0) }
        return (0..<channels).map { i in
            SCNGeometrySource(data: storage, semantic: .texcoord, vectorCount: s.vectorCount, usesFloatComponents: true,
                componentsPerVector: 2, bytesPerComponent: 4, dataOffset: i * 8, dataStride: MemoryLayout<T>.stride)
        }
    }

    static func prepare(_ g: SCNGeometry, belly: Bool) throws -> SCNGeometry {
        guard g.sources(for: .texcoord).count == 1, let points = g.sources(for: .vertex).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let seam = try belly ? BellySquishSurface.seamMask(geometry:g) : { _ in Float(0) }
        let aux = try belly
            ? attributes(positions: points, channels: 1) { SIMD2<Float>(PufferSurfacePose.Target.pressBelly.offset(at:$0).x, seam($0)) }
            : attributes(positions: points, channels: 7, field: CompactBodyField.init)
        let out = SCNGeometry(sources: g.sources + aux, elements: g.elements)
        out.materials = g.materials
        for material in out.materials { material.lightingModel = .constant }
        out.shaderModifiers = [.geometry: belly ? BellySquishSurface.geometryModifier : bodyModifier, .fragment: CompactPetShading.studio]
        out.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "puffMouth")
        out.setValue(NSValue(scnVector4:SCNVector4Zero),forKey:"puffSkinContact")
        if belly { out.setValue(NSValue(scnVector4: SCNVector4Zero), forKey:"puffBellyContact") }
        if !belly { out.setValue(NSValue(scnVector4: SCNVector4Zero), forKey:"puffPlay"); out.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "puffEye");out.setValue(NSValue(scnVector4: SCNVector4Zero), forKey: "puffFace") }
        return out
    }

    private static let bodyModifier = """
        #pragma arguments
        float4 puffSkinContact;
        float4 puffFace;
        float4 puffPlay;
        float4 puffEye;
        float4 puffMouth;
        #pragma body
        float3 puffSkinRest=_geometry.position.xyz;
        float2 e=_geometry.texcoords[1], gf=_geometry.texcoords[2], fc=_geometry.texcoords[3];
        float2 cp=_geometry.texcoords[4], p=_geometry.texcoords[5], o=_geometry.texcoords[6], oz=_geometry.texcoords[7];
        float playFin = _geometry.position.z >= 0.0 ? puffPlay.x : puffPlay.y;
        _geometry.position.y += gf.y * playFin;
        _geometry.position.xyz += float3(e.x,e.y,0)*puffFace.x + float3(0,0,gf.x)*puffFace.y
            + float3(0,gf.y,fc.x)*puffFace.z + float3(fc.y,0,cp.x)*puffFace.w
            + float3(cp.y,p)*puffMouth.x + float3(o,oz.x)*puffMouth.y + float3(0,puffEye.y,puffEye.x)*oz.y;
        """ + "\n" + WholeSkinShader.field
    private static let bellyModifier = """
        #pragma arguments
        float4 puffMouth;
        #pragma body
        _geometry.position.x += _geometry.texcoords[1].x * puffMouth.z;
        """
}

