import Foundation
import Testing
@testable import PuffPuffApp

struct PatrolLandingTests {
    private let bounds = CGRect(x: -980, y: 42, width: 930, height: 640)
    private let size = CGSize(width: 120, height: 104)

    private func leaving(_ origin: CGPoint, seed: UInt64 = 42) -> DesktopMotion {
        var m = DesktopMotion(origin: origin, limits: bounds, at: 0,
            timing: .init(peekWait: 99...99, swimWait: 1...1, turnWait: 99...99), seed: seed)
        m.advance(at: 1, contactPose: nil)
        return m
    }

    private func finish(_ origin: DesktopMotion) -> CGPoint {
        var sim = origin
        for i in 1...60 {
            sim.advance(at: 1 + Double(i)/10, contactPose: nil)
            if sim.activity == .idle { break }
        }
        return sim.appearance.origin
    }

    @Test func sameRailAndCalmStartWhileParkingOutsideTheBlocker() {
        for start in [CGPoint(x: bounds.minX+45, y: bounds.midY), CGPoint(x: bounds.maxX-50, y: bounds.midY),
                      CGPoint(x: bounds.midX, y: bounds.minY+57), CGPoint(x: bounds.midX, y: bounds.maxY-58)] {
            for seed in UInt64(1)...8 {
                var m = leaving(start, seed: seed)
                let stopped = finish(m)
                let overlay = CGRect(origin: stopped, size: size).insetBy(dx: -2, dy: -2)
                m.avoidSealedLanding(size: size, above: [overlay])
                #expect(m.activity == .swim && m.appearance.origin == start)
                let other = finish(m)
                #expect(other != stopped && other != start)
                #expect(bounds.contains(other))
                #expect(!overlay.intersects(CGRect(origin: other, size: size)))
                #expect(abs(other.x-stopped.x) < 0.0001 || abs(other.y-stopped.y) < 0.0001)
            }
        }
    }
    @Test func noAlternativeSkipsOnlyThisTripAndDoesNotMoveThePet() {
        let start = CGPoint(x: bounds.midX, y: bounds.minY + 59)
        var m = leaving(start)
        let left = CGRect(x: start.x-300, y: start.y-100, width: 340, height: 310)
        let right = CGRect(x: start.x+92, y: start.y-100, width: 340, height: 310)
        let destination = CGRect(origin: finish(m), size: size)
        #expect(left.contains(destination) || right.contains(destination))
        m.avoidSealedLanding(size: size, above: [left, right])
        #expect(m.activity == .idle && m.appearance.origin == start)
        m.advance(at: 1.99, contactPose: nil)
        #expect(m.activity == .idle && m.appearance.origin == start)
        m.advance(at: 2.01, contactPose: nil)
        #expect(m.activity == .swim && m.appearance.origin == start)
    }
    @Test func partialCoverLateCoverAndManualDropDoNotRedirect() {
        let start = CGPoint(x: bounds.midX, y: bounds.minY + 59)
        var m = leaving(start)
        let target = finish(m)
        let cover = CGRect(origin: target, size: size).insetBy(dx: -1, dy: -1)
        m.avoidSealedLanding(size: size, above: [cover.insetBy(dx: 3, dy: 3)])
        #expect(finish(m) == target)
        m.advance(at: 1.4, contactPose: nil)
        m.avoidSealedLanding(size: size, above: [cover])
        #expect(finish(m) == target)
        m.interrupt(); m.followGrab(to: target)
        m.avoidSealedLanding(size: size, above: [cover])
        #expect(m.activity == .contact && m.appearance.origin == target)
    }

    @Test func missingEitherRegionCannotProveFullObstruction() {
        #expect(PettingFootprint(head: [], belly: [.zero]) == nil)
        #expect(PettingFootprint(head: [.zero], belly: []) == nil)
        #expect(PettingFootprint.core([]) == nil)
    }

    @Test func partialCanvasAndSeparateOverlaysOnlyVetoBothFullyBlockedRegions() throws {
        let start = CGPoint(x: bounds.midX, y: bounds.minY+59)
        let initial = leaving(start)
        let target = finish(initial)
        let head = [CGPoint(x: 42,y: 70), CGPoint(x: 60,y: 76), CGPoint(x: 76,y: 69)]
        let belly = [CGPoint(x: 37,y: 36), CGPoint(x: 62,y: 25), CGPoint(x: 81,y: 35)]
        let shape = try #require(PettingFootprint(head: head, belly: belly))
        #expect(PettingFootprint.core(head) == head[1])
        #expect(PettingFootprint.core(belly) == belly[1])
        let a = CGRect(x: target.x+27, y: target.y+61, width: 70, height: 23)
        let b = CGRect(x: target.x+27, y: target.y+20, width: 70, height: 23)
        let union = a.union(b)
        for covers in [[a], [b], [a, b], [union]] {
            var m = initial
            var probes = 0
            m.avoidSealedLanding(size: size, above: covers) { probes += 1; return shape }
            let changes = covers.count==2 || covers.first==union
            #expect(probes == 1)
            #expect(m.appearance.origin == start)
            #expect((finish(m) != target) == changes)
        }
    }

    @Test func noNewSamplingForEmptyOrDistantObstaclesAndNoLateReroute() {
        let start = CGPoint(x: bounds.midX, y: bounds.minY+59)
        var m = leaving(start)
        let target = finish(m)
        var calls = 0
        m.avoidSealedLanding(size: size, above: []) { calls+=1;return nil }
        m.avoidSealedLanding(size: size, above: [CGRect(x:0,y:10000,width:100,height:200)]) { calls+=1;return nil }
        m.advance(at: 1.2, contactPose: nil)
        m.avoidSealedLanding(size: size, above: [CGRect(origin: target, size: size)]) { calls+=1;return nil }
        #expect(calls==0 && finish(m)==target)
    }
}
