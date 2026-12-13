import Foundation
import PuffPuffInteraction
import Testing

@testable import PuffPuffApp

struct IdleHoverTests {
    private let limits = CGRect(x: -820, y: 45, width: 760, height: 460)
    private let anchors = [
        CGPoint(x: -820, y: 45), CGPoint(x: -60, y: 45),
        CGPoint(x: -820, y: 505), CGPoint(x: -60, y: 505),
    ]

    @Test func uninterruptedQuietHoverShowsBothDirectionsPromptlyAtEveryScreenCorner() {
        for seed in UInt64(0)..<16 {
            for anchor in anchors {
                var timing=DesktopMotion.Timing()
                timing.swimWait=100...100 // Isolate quiet hover; the default now departs for the edge earlier.
                var motion = DesktopMotion(origin: anchor, limits: limits, at: 0, timing:timing, seed: seed)
                var firstPeak = 0.0
                var left = 0.0
                var right = 0.0
                var lastX = 0.0
                for frame in 0...192 {
                    let t = Double(frame) / 24
                    motion.advance(at: t, contactPose: nil)
                    let x = motion.appearance.hoverX
                    if t <= 2.0 { firstPeak = max(firstPeak, abs(x)) }
                    left = min(left, x)
                    right = max(right, x)
                    #expect(motion.appearance.origin == anchor && motion.activity == .idle)
                    #expect(abs(x) <= IdleHover.maximumOffset && abs(x - lastX) < 0.0022)
                    lastX = x
                }
                #expect(firstPeak > 0.018 && left < -0.018 && right > 0.018)
            }
        }
    }

    @Test func theAnchorDoesNotWalkAndCrossingsVaryInLengthAndDuration() {
        var hover = IdleHover(seed: 1234)
        var visible = 0.0
        var previous = 0.0
        var peaks: [Double] = []
        var pauses: [Int] = []
        var hold = 0
        for frame in 0...12000 {
            let t = Double(frame) / 60
            let next = hover.sample(at: t, enabled: true, from: visible)
            #expect(abs(next) <= IdleHover.maximumOffset)
            if abs(next - visible) < 0.000000001 {
                hold += 1
            } else if hold > 1 {
                peaks.append(previous)
                pauses.append(hold)
                hold = 0
            } else {
                hold = 0
            }
            previous = visible
            visible = next
        }
        #expect(peaks.count > 35)
        #expect((pauses.max() ?? 0) - (pauses.min() ?? 0) > 10)
        #expect((peaks.map(abs).max() ?? 0) - (peaks.map(abs).min() ?? 0) > 0.004)
    }

    @Test func touchFreezesEitherHoverExtremeAndRecontactDoesNotTeleport() {
        for sign in [-1.0, 1.0] {
            let anchor = limits.origin
            var motion = DesktopMotion(origin: anchor, limits: limits, at: 0, seed: 17)
            var t = 0.0
            repeat {
                t += 1.0 / 60
                motion.advance(at: t, contactPose: nil)
            } while motion.appearance.hoverX * sign < 0.019 && t < 8.5
            let pose = motion.appearance
            #expect(pose.hoverX * sign >= 0.019)
            let accepted = motion.interrupt()
            #expect(accepted)
            motion.advance(at: t, contactPose: pose.pose)
            #expect(motion.appearance == pose)
            motion.advance(at: t + 0.6, contactPose: PetPose(eyelidClosure: 0.8))
            #expect(motion.appearance.hoverX == pose.hoverX && motion.appearance.origin == anchor)
            motion.advance(at: t + 0.61, contactPose: PetPose(eyelidClosure: 0.8), isReleasing: true)
            #expect(motion.appearance.hoverX == pose.hoverX)
            motion.advance(at: t + 0.73, contactPose: PetPose(eyelidClosure: 0.5), isReleasing: true)
            let midway = motion.appearance
            #expect(abs(midway.hoverX) < abs(pose.hoverX) && midway.hoverX * sign > 0)
            let retouch = motion.interrupt()
            #expect(retouch)
            motion.advance(at: t + 0.73, contactPose: midway.pose)
            #expect(motion.appearance == midway)
            motion.advance(at: t + 0.83, contactPose: nil)
            motion.advance(at: t + 1.55, contactPose: nil)
            #expect(motion.appearance.hoverX == 0 && motion.appearance.origin == anchor)
        }
    }

    @Test func largerActionsEaseOutHoverInsteadOfMovingTheWholeWindowOrSnapping() {
        let far = 500.0...500.0
        for kind in [DesktopMotion.Activity.swim, .turn, .peek] {
            let soon = 2.0...2.0
            let timing = DesktopMotion.Timing(
                peekWait: kind == .peek ? soon : far,
                swimWait: kind == .swim ? soon : far,
                turnWait: kind == .turn ? soon : far)
            var motion = DesktopMotion(origin: anchors[0], limits: limits, at: 0, timing: timing, seed: 557)
            var previous = 0.0
            var start = 0.0
            for frame in 0...162 {
                let t = Double(frame) / 60
                motion.advance(at: t, contactPose: nil)
                let x = motion.appearance.hoverX
                if frame == 120 {
                    #expect(motion.activity == kind)
                    start = x
                }
                #expect(abs(x - previous) < 0.0022)
                if kind == .peek { #expect(motion.appearance.origin == anchors[0]) }
                previous = x
            }
            #expect(abs(start) > 0.01 && abs(previous) < 0.000001)
        }
    }
}
