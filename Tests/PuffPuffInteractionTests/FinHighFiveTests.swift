import Foundation
import Testing
import PuffPuffInteraction

struct FinHighFiveTests {
    @Test func leftAndRightMirrorWithASeparateTrailingAnswerAndNoLingeringOrSecondRelease() {
        let q = CGPoint(x: 37, y: 80)
        var a = FinHighFive(), b = FinHighFive()
        let accepted1 = a.begin(.left, at: q, time: 10); #expect(accepted1); let accepted2 = b.begin(.right, at: q, time: 10); #expect(accepted2)
        let prep = a.frame(at: 10.2)
        #expect(prep.leftFin < 0 && prep.rightFin == 0 && prep.gaze < 0)
        let accepted3 = a.begin(.right, at: q, time: 10.3); #expect(!accepted3)
        let accepted4 = a.end(.left, at: q, time: 10.5); #expect(accepted4); let accepted5 = b.end(.right, at: q, time: 10.5); #expect(accepted5)
        #expect(a.frame(at: 10.5) == prep)
        let accepted6 = a.end(.left, at: q, time: 10.51); #expect(!accepted6)
        for step in 0...80 {
            let time = 10.5 + Double(step) / 100
            let l = a.frame(at:time), r = b.frame(at:time)
            #expect(l.leftFin == r.rightFin && l.rightFin == r.leftFin)
            #expect(l.roll == -r.roll && l.gaze == -r.gaze)
            #expect(abs(l.leftFin) <= 1 && abs(l.rightFin) <= 1 && abs(l.gaze) <= 1 && abs(l.roll) < 0.06)
        }
        #expect(a.frame(at: 10.65).leftFin > 0.85 && a.frame(at: 10.65).rightFin == 0)
        #expect(a.frame(at: 10.84).rightFin > 0.33)
        #expect(a.frame(at: 10.5 + FinHighFive.releaseDuration + 0.01) == .neutral)
        #expect(a.frame(at: .nan) == .neutral)
        b.cancel(); #expect(b.frame(at: 10.65) == .neutral)
    }

    @Test func lostBlockedDraggedAndInvalidEventsNeverTransferOrResumeUntilANewDown() {
        let p = CGPoint(x: 9, y: 10)
        for (side,point,t) in [(PectoralSide?.none, p, 1.1),(.right,p,1.1),
                              (.left,CGPoint(x:12,y:14),1.1),(.left,p,0.9),
                              (.left,CGPoint(x: CGFloat.nan,y:10),1.1),(.left,p,Double.nan)] {
            var g = FinHighFive()
            let accepted7 = g.begin(.left, at: p, time: 1); #expect(accepted7)
            g.track(side, at:point, time:t)
            g.track(.left, at:p, time: 1.5)
            #expect(g.activeSide == nil)
            let accepted8 = g.end(.left, at:p, time:1.7); #expect(!accepted8)
            #expect(g.frame(at:1.8) == .neutral)
            let accepted9 = g.begin(.right, at:p, time:2); #expect(accepted9)
            let accepted10 = g.end(.right, at:CGPoint(x:13.9,y:10), time:2.01); #expect(accepted10)
        }
    }

    @Test func finRootAndSideAreModelSurfaceSpecificNotWindowMargins() {
        for side in [PectoralSide.left, .right] {
            let s: Float = side == .left ? 1 : -1
            let camera = SIMD3<Float>(1.2, 0, 0.4*s)
            #expect(FinHighFiveSurface.side(at: [0.055,-0.197,0.384*s],camera:camera) == side)
            #expect(FinHighFiveSurface.side(at: [0.070,-0.090,0.475*s],camera:camera) == side)
            #expect(FinHighFiveSurface.side(at: [0.07,-0.1,-0.475*s],camera:camera) == nil)
            for p: SIMD3<Float> in [[0.07,-0.08,0.380*s],[-0.41,-0.09,0.44*s],[0.36,0.04,0.22*s],
                                     [0.04,0.11,0.42*s],[0.10,-0.28,0.41*s],[.nan,0,0.4*s]] {
                #expect(FinHighFiveSurface.side(at:p,camera:camera) == nil)
            }
        }
        #expect(FinHighFiveSurface.side(at:[0.07,-0.1,0.48],camera:[-1.2,0,0]) == nil)
    }
}
