import Foundation
import SceneKit
import simd

/// Rest-surface topology, as in the reference collision setup. A single small index
/// spans both meshes: the nearest triangle (including the back and fins) wins.
struct PickTriangle {
    let a: UInt32
    let b: UInt32
    let c: UInt32
    let belly: Bool
}

final class CompactPetPicker {
    struct Hit { let t: Float; let belly: Bool; let restPoint: SIMD3<Float> }
    private struct Node {
        var lo: SIMD3<Float>
        var hi: SIMD3<Float>
        var start: Int
        var count: Int
        var right = -1
    }
    private let vertices: [SIMD3<Float>]
    private var faces: [PickTriangle]
    private var nodes: [Node] = []

    init(vertices: [SIMD3<Float>], faces: [PickTriangle]) {
        self.vertices = vertices
        self.faces = faces
        nodes.reserveCapacity(max(1, faces.count / 3))
        if !faces.isEmpty { _ = build(0, faces.count, depth: 0) }
    }

    private func build(_ begin: Int, _ end: Int, depth: Int) -> Int {
        var lo = SIMD3<Float>(repeating: .infinity), hi = -lo
        for i in begin..<end {
            let t = faces[i], a = vertices[Int(t.a)], b = vertices[Int(t.b)], c = vertices[Int(t.c)]
            lo = simd_min(lo, simd_min(a, simd_min(b, c)))
            hi = simd_max(hi, simd_max(a, simd_max(b, c)))
        }
        let id = nodes.count
        nodes.append(Node(lo: lo, hi: hi, start: begin, count: end - begin))
        if end - begin <= 10 || depth >= 36 { return id }
        let d = hi - lo, axis = d.x >= d.y && d.x >= d.z ? 0 : d.y >= d.z ? 1 : 2
        let plane = 1.5 * (lo[axis] + hi[axis])
        var split = begin
        for i in begin..<end {
            let t = faces[i]
            if vertices[Int(t.a)][axis] + vertices[Int(t.b)][axis] + vertices[Int(t.c)][axis] < plane {
                if i != split { faces.swapAt(i, split) }
                split += 1
            }
        }
        if split == begin || split == end { split = (begin + end) / 2 }
        let left = build(begin, split, depth: depth + 1)
        let right = build(split, end, depth: depth + 1)
        nodes[id].start = left; nodes[id].right = right; nodes[id].count = 0
        return id
    }

    func nearest(from origin: SIMD3<Float>, direction d: SIMD3<Float>, finPose: FinPickPose = .neutral, skin: SkinContactFrame = .rest, anySurface: Bool = false) -> Hit? {
        guard !nodes.isEmpty, simd_length_squared(d) > 0 else { return nil }
        var nearest = Float.infinity, isBelly = false, rest = SIMD3<Float>.zero
        let inv = SIMD3<Float>(
            1 / (abs(d.x) < 1e-12 ? (d.x < 0 ? -1e-12 : 1e-12) : d.x),
            1 / (abs(d.y) < 1e-12 ? (d.y < 0 ? -1e-12 : 1e-12) : d.y),
            1 / (abs(d.z) < 1e-12 ? (d.z < 0 ? -1e-12 : 1e-12) : d.z))
        // A small swept model-space box around each true pectoral avoids any
        // extra leaf deformation on unrelated eye, head, belly and skirt rays.
        let warp = finPose.needsDeformation(from: origin, inverseDirection: inv)
        // The GPU field displaces every affected vertex along *one* constant unit axis,
        // with magnitude A*(1-q)^3*(3.65*q-1), q=distance^2/radius^2. The old +/-0.076
        // box on all three axes made tiny front-surface leaves as wide as the entire dent.
        // Bound the actual polynomial over each leaf/node, including its inner shoulder.
        let active=skin.active,axis=active ? skin.axis:.zero
        let radius2=SkinContactFrame.radius*SkinContactFrame.radius,amplitude=SkinContactFrame.amplitude*skin.depth
        let extremum:Float=6.65/14.6
        @inline(__always) func field(_ q:Float)->Float {let a=1-q;return amplitude*a*a*a*(3.65*q-1)}
        func visit(_ index: Int) {
            if anySurface && nearest.isFinite {return}
            let n = nodes[index]
            var lo = n.lo, hi = n.hi
            var skinNode=false
            if active {
                let c=skin.center, closest=simd_max(.zero,simd_max(lo-c,c-hi))
                let qmin=simd_length_squared(closest)/radius2
                if qmin<1.00001 {
                    let farthest=simd_max(abs(lo-c),abs(hi-c))
                    let qmax=min(1,simd_length_squared(farthest)/radius2)
                    let x=field(min(qmin,1)),y=field(qmax)
                    var lower=min(x,y),upper=max(x,y)
                    if qmin<=extremum && extremum<=qmax {let h=field(extremum);lower=min(lower,h);upper=max(upper,h)}
                    // Conservative ulp buffer: this bounds all deformed vertices, hence their triangles.
                    let l=axis*lower,h=axis*upper,eps=SIMD3<Float>(repeating:0.000002)
                    lo+=simd_min(l,h)-eps;hi+=simd_max(l,h)+eps;skinNode=true
                }
            }
            if warp {
                var fl=n.lo,fh=n.hi
                finPose.expand(lo:&fl,hi:&fh)
                lo+=fl-n.lo;hi+=fh-n.hi
            }
            let a = (lo - origin) * inv, b = (hi - origin) * inv
            let near = simd_min(a, b), far = simd_max(a, b)
            guard max(0, near.x, near.y, near.z) <= min(nearest, far.x, far.y, far.z) else { return }
            if n.count == 0 { visit(n.start); visit(n.right); return }
            for i in n.start..<(n.start + n.count) {
                let f = faces[i], a0 = vertices[Int(f.a)], b0 = vertices[Int(f.b)], c0 = vertices[Int(f.c)]
                let warped = warp && !f.belly
                func display(_ p:SIMD3<Float>)->SIMD3<Float> {
                    let base=warped ? finPose.display(p) : p
                    if skinNode {
                        let q=simd_length_squared(p-skin.center)/radius2
                        if q<1 {return base+axis*field(q)}
                    }
                    return base
                }
                let a=display(a0),e1=display(b0)-a,e2=display(c0)-a
                let p = simd_cross(d, e2), det = simd_dot(e1, p)
                if abs(det) < 1e-10 { continue }
                let delta = origin - a
                let u = simd_dot(delta, p) / det
                if u < 0 || u > 1 { continue }
                let q = simd_cross(delta, e1), v = simd_dot(d, q) / det
                if v < 0 || u + v > 1 { continue }
                let t = simd_dot(e2, q) / det
                if t >= 0 && t < nearest {
                    nearest = t; isBelly = f.belly
                    if anySurface {return} // Aperture ring only asks if this ray touches ANY displayed triangle.
                    rest = (warped || skinNode) ? a0 + u * (b0 - a0) + v * (c0 - a0) : origin + t * d
                }
            }
        }
        visit(0)
        return nearest.isFinite ? Hit(t: nearest, belly: isBelly, restPoint: rest) : nil
    }

    static func append(_ geometry: SCNGeometry, inModel transform: simd_float4x4, belly: Bool,
        vertices: inout [SIMD3<Float>], faces: inout [PickTriangle]) throws {
        guard let s = geometry.sources(for: .vertex).first, s.componentsPerVector == 3, s.usesFloatComponents,
            s.bytesPerComponent == 4, s.dataStride >= 12, (1...2_000_000).contains(s.vectorCount),
            s.dataOffset >= 0, s.data.count >= s.dataOffset + (s.vectorCount - 1) * s.dataStride + 12,
            UInt64(vertices.count) + UInt64(s.vectorCount) <= UInt32.max else { throw CocoaError(.fileReadCorruptFile) }
        let base = UInt32(vertices.count)
        vertices.reserveCapacity(vertices.count + s.vectorCount)
        s.data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<s.vectorCount {
                let j = s.dataOffset + i * s.dataStride
                let p = transform * SIMD4<Float>(raw.loadUnaligned(fromByteOffset: j, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: j+4, as: Float.self), raw.loadUnaligned(fromByteOffset: j+8, as: Float.self), 1)
                vertices.append([p.x,p.y,p.z])
            }
        }
        for e in geometry.elements {
            guard e.primitiveType == .triangles, [1,2,4].contains(e.bytesPerIndex),
                e.primitiveCount <= e.data.count / (3 * e.bytesPerIndex) else { throw CocoaError(.fileReadCorruptFile) }
            faces.reserveCapacity(faces.count + e.primitiveCount)
            try e.data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                func read(_ i: Int) -> UInt32 {
                    switch e.bytesPerIndex { case 1: UInt32(raw[i]); case 2: UInt32(raw.loadUnaligned(fromByteOffset: i*2, as: UInt16.self))
                    default: raw.loadUnaligned(fromByteOffset: i*4, as: UInt32.self) }
                }
                for i in 0..<e.primitiveCount {
                    let a = read(i*3), b = read(i*3+1), c = read(i*3+2)
                    guard max(a,b,c) < UInt32(s.vectorCount) else { throw CocoaError(.fileReadCorruptFile) }
                    faces.append(PickTriangle(a: base+a, b: base+b, c: base+c, belly: belly))
                }
            }
        }
    }
}

extension CompactPetPicker {
    /// Support of a plane in the model's coordinates. Reuse the existing pick
    /// tree: most branches lie far inside the silhouette and are never visited.
    private func reach(_ axis: SIMD3<Float>, fins: FinPickPose, slack: Float) -> Float {
        var best = -Float.infinity
        // A rubbing reversal changes the sign of the tail kick. Bound its
        // entire sweep, or a stationary hand would see the framing jump.
        // FinPickPose adds base to each fin (Y); only base moves the tail (Z).
        let tail = copysign(slack, axis.z)
        let fin = copysign(slack, axis.y) - tail
        let limits = FinPickPose(base: fins.base + tail, left: fins.left + fin, right: fins.right + fin)
        func bound(_ i: Int) -> Float {
            var lo = nodes[i].lo, hi = nodes[i].hi
            limits.expand(lo: &lo, hi: &hi)
            return simd_dot(axis, lo.replacing(with: hi, where: axis .> 0))
        }
        func visit(_ i: Int) {
            let n = nodes[i]
            if n.count == 0 {
                let a = bound(n.start), b = bound(n.right)
                if a > b {
                    if a > best { visit(n.start) }
                    if b > best { visit(n.right) }
                } else {
                    if b > best { visit(n.right) }
                    if a > best { visit(n.start) }
                }
            } else {
                // Only the outer fins and tail have non-zero finUp weights.
                let flexible = n.lo.x < -0.34 || n.lo.z < -0.36 || n.hi.z > 0.36
                for j in n.start ..< n.start + n.count {
                    let f = faces[j]
                    func value(_ idx: UInt32) -> Float {
                        let p = vertices[Int(idx)]
                        return simd_dot(axis, flexible && !f.belly ? limits.display(p) : p)
                    }
                    best = max(best, value(f.a), value(f.b), value(f.c))
                }
            }
        }
        if !nodes.isEmpty { visit(0) }
        return best
    }

    /// A lopsided belly anchor (especially with an interrupted rail swim)
    /// can carry the other side of the puffed fish outside its transparent
    /// canvas. Fit the *actual* turned mesh to all four perspective planes.
    /// This is an adjustment of the drawn/picked root, never the panel.
    func bellyAdjustment(modelToWorld m: simd_float4x4, cameraZ: Float,
                         slopes: SIMD2<Float>, fins: FinPickPose, slack: Float) -> SIMD3<Float> {
        guard !nodes.isEmpty else { return .zero }
        func overshoot(_ n: SIMD3<Float>) -> Float {
            let plane = m.transpose * SIMD4<Float>(n, 0)
            return reach([plane.x, plane.y, plane.z], fins: fins, slack: slack) + plane.w - cameraZ * n.z
        }
        let lower = SIMD2<Float>(overshoot([-1, 0, slopes.x]), overshoot([0, -1, slopes.y]))
        let upper = SIMD2<Float>(overshoot([ 1, 0, slopes.x]), overshoot([0,  1, slopes.y]))
        // Ease into a framing correction; leave poses with room unchanged.
        func ramp(_ d: Float, _ k: Float = 0.008) -> Float {
            if d <= -k { return 0 }
            if d >= k { return d }
            return (d + k) * (d + k) / (4 * k)
        }
        // Only when re-centering alone cannot fit both edges, ease back by
        // the minimum required depth. Never change the original mesh scale.
        let gap = (lower + upper) / (2 * slopes)
        let z = ramp(max(gap.x, gap.y), 0.006)
        let lo = lower - z * slopes, hi = upper - z * slopes
        return [ramp(lo.x) - ramp(hi.x), ramp(lo.y) - ramp(hi.y), -z]
    }
}
