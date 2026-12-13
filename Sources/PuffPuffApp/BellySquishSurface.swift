import SceneKit
import simd
import PuffPuffInteraction

/// Retains the approved rest mesh and its stitched boundary. SceneKit computes one signed
/// differential from the belly's *existing* 2-float attribute; it needs no new vertex buffer.
enum BellySquishSurface {
    static func skewOffset(at point: SIMD3<Float>) -> SIMD3<Float> {
        let press = PufferSurfacePose.Target.pressBelly.offset(at: point).x
        // The fish faces +X, and model -Z appears to the viewer's right.
        let side = max(-1, min(1, -point.z / 0.145))
        return [0.88 * side * press, 0, 0.32 * press]
    }

    /// Blend only inside this material island. UV duplicates must be welded before
    /// counting border edges, or UV cuts would leave immobile lines down the belly.
    static func seamMask(geometry: SCNGeometry) throws -> (SIMD3<Float>) -> Float {
        guard let source=geometry.sources(for:.vertex).first,source.usesFloatComponents,
              source.vectorCount>0,source.dataStride>=12,source.bytesPerComponent==4,
              source.data.count>=source.dataOffset+(source.vectorCount-1)*source.dataStride+12 else {throw CocoaError(.fileReadCorruptFile)}
        var index=[SIMD3<Int32>:Int](), points=[SIMD3<Float>](), welded=[Int]()
        source.data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
            for i in 0..<source.vectorCount {
                let j=source.dataOffset+i*source.dataStride
                let p=SIMD3<Float>(raw.loadUnaligned(fromByteOffset:j,as:Float.self),raw.loadUnaligned(fromByteOffset:j+4,as:Float.self),raw.loadUnaligned(fromByteOffset:j+8,as:Float.self))
                let q=SIMD3<Int32>((p*100_000).rounded(.toNearestOrAwayFromZero))
                if let id=index[q] {welded.append(id)}
                else {let id=points.count;index[q]=id;points.append(p);welded.append(id)}
            }
        }
        var edges=[UInt64:Int]()
        for e in geometry.elements {
            guard e.primitiveType == .triangles,[1,2,4].contains(e.bytesPerIndex),e.data.count>=e.primitiveCount*3*e.bytesPerIndex else{throw CocoaError(.fileReadCorruptFile)}
            try e.data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
                func vert(_ i:Int) throws -> Int {
                    let id:Int
                    switch e.bytesPerIndex {
                    case 1:id=Int(raw[i])
                    case 2:id=Int(raw.loadUnaligned(fromByteOffset:i*2,as:UInt16.self))
                    default:id=Int(raw.loadUnaligned(fromByteOffset:i*4,as:UInt32.self))
                    }
                    guard id<welded.count else{throw CocoaError(.fileReadCorruptFile)}
                    return welded[id]
                }
                for t in 0..<e.primitiveCount {
                    let ids=try (vert(3*t),vert(3*t+1),vert(3*t+2))
                    for (a,b) in [(ids.0,ids.1),(ids.1,ids.2),(ids.2,ids.0)] where a != b {
                        edges[(UInt64(min(a,b))<<32)|UInt64(max(a,b)),default:0]+=1
                    }
                }
            }
        }
        var boundary=Set<Int>()
        for (k,n) in edges where n==1 {boundary.insert(Int(k>>32));boundary.insert(Int(k & 0xffffffff))}
        guard !boundary.isEmpty else{return {_ in 0}}
        // Only inspect neighboring cells; startup scratch tables are discarded after packing
        // the one scalar into the spare half of the belly's existing two-float attribute.
        let width:Float=0.050
        func cell(_ p:SIMD3<Float>)->SIMD3<Int32>{SIMD3<Int32>((p/width).rounded(.down))}
        var grid=[SIMD3<Int32>:[SIMD3<Float>]]()
        for i in boundary {grid[cell(points[i]),default:[]].append(points[i])}
        return { p in
            let c=cell(p);var d=width*width
            for x:Int32 in -1...1 {for y:Int32 in -1...1 {for z:Int32 in -1...1 {
                if let bucket=grid[c &+ SIMD3<Int32>(x,y,z)] {for q in bucket{d=min(d,simd_distance_squared(p,q))}}
            }}}
            let t=min(1,max(0,(sqrt(d)-0.002)/(width-0.002)));return t*t*(3-2*t)
        }
    }

    static let geometryModifier = """
        #pragma arguments
        float4 puffMouth;
        float4 puffBellyContact;
        float4 puffSkinContact;
        #pragma body
        float3 puffSkinRest=_geometry.position.xyz;
        float2 bellyField=_geometry.texcoords[1];
        float3 p=_geometry.position.xyz;
        _geometry.position.x += bellyField.x * puffMouth.z;
        if (abs(puffBellyContact.w)>0.00001 && bellyField.y>0.0) {
            // Inward central dimple, shallow broad swelling just outside it. The local
            // Jacobian updates the studio normals, so even a front view reads indentation.
            float3 center=puffBellyContact.xyz;
            float3 invR=float3(6.0,8.8,6.7);
            float3 rel=p-center;
            float r2=dot(rel*invR,rel*invR);
            float inner=exp(-1.50*r2), broad=exp(-0.56*r2);
            float amp=bellyField.y*puffBellyContact.w;
            float height=amp*(-0.086*inner+0.019*broad);
            float3 gradient=amp*2.0*rel*invR*invR*(0.129*inner-0.01064*broad);
            // Use a stable, outward local support direction; don't extrude individual
            // spike facets along their different normals.
            float3 axis=normalize(float3(0.88, -0.52, center.z*2.1));
            float pull=bellyField.y*inner*puffMouth.w;
            _geometry.position.xyz += axis*height + float3(0.0,0.005,-0.017)*pull;
            float3 n=normalize(_geometry.normal);
            _geometry.normal=normalize(n - gradient*(dot(n,axis)/(1.0+dot(gradient,axis))));
        }
        """ + "\n" + WholeSkinShader.field

    static func mouth(_ play: BellySquishPose, over base: MouthPose) -> MouthPose {
        guard play.breath > 0 else { return base }
        return MouthPose(pout: max(base.pout, play.breath * 0.48),
                         opening: max(base.opening, play.breath), cheeks: base.cheeks)
    }
}
