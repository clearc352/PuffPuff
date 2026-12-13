import Foundation
import Testing
import simd

@testable import PuffPuffApp

struct CompactRendererTests {
    @Test func foremostSurfaceWinsOnBothSides() throws {
        let v: [SIMD3<Float>] = [
            [-1,-1,0], [1,-1,0], [0,1,0], [-1,-1,0.5], [1,-1,0.5], [0,1,0.5],
        ]
        // Exercise both internal nodes and leaves. The body is nearer from the front.
        let belly = PickTriangle(a: 0, b: 1, c: 2, belly: true)
        let body = PickTriangle(a: 3, b: 4, c: 5, belly: false)
        let p = CompactPetPicker(vertices: v, faces: Array(repeating: belly, count: 12) + [body])
        let front = try #require(p.nearest(from: [0,0,2], direction: [0,0,-1]))
        #expect(!front.belly)
        #expect(abs(front.t - 1.5) < 1e-6)
        let back = try #require(p.nearest(from: [0,0,-1], direction: [0,0,1]))
        #expect(back.belly)
        #expect(abs(back.t - 1) < 1e-6)
        #expect(p.nearest(from: [2,0,2], direction: [0,0,-1]) == nil)
        #expect(p.nearest(from: [0,0,2], direction: [1,0,0]) == nil)
        #expect(p.nearest(from: [0,0,2], direction: .zero) == nil)
    }

    @Test func emptyPickSurfaceNeverTriggers() {
        let picker = CompactPetPicker(vertices: [], faces: [])
        #expect(picker.nearest(from: .zero, direction: [0,0,1]) == nil)
    }

    @Test func compactFieldPreservesEveryReferenceComponent() {
        #expect(MemoryLayout<CompactBodyField>.stride == 7 * MemoryLayout<SIMD2<Float>>.stride)
        let points: [SIMD3<Float>] = [
            [0.4,0.045,0.21], [0.342,-0.064,-0.17], [0.425,-0.066,0.026],
            [-0.49,-0.10,0.47], [0.43,-0.081,0], [0.45,-0.068,-0.018],
        ]
        for p in points {
            typealias T = PufferSurfacePose.Target
            let f = CompactBodyField(p)
            #expect(SIMD3(f.eye.x,f.eye.y,0) == T.relaxFace.offset(at:p))
            #expect(SIMD3(0,0,f.gazeFin.x) == T.gazeRight.offset(at:p))
            #expect(SIMD3(0,0,-f.gazeFin.x) == T.gazeLeft.offset(at:p))
            #expect(SIMD3(0,f.gazeFin.y,f.finCheek.x) == T.finUp.offset(at:p))
            #expect(SIMD3(0,-f.gazeFin.y,-f.finCheek.x) == T.finDown.offset(at:p))
            #expect(SIMD3(f.finCheek.y,0,f.cheekPout.x) == T.puffCheeks.offset(at:p))
            #expect(SIMD3(f.cheekPout.y,f.poutYZ.x,f.poutYZ.y) == T.mouthPout.offset(at:p))
            #expect(SIMD3(f.openXY.x,f.openXY.y,f.openZ.x) == T.mouthOpening.offset(at:p))
        }
    }
}
