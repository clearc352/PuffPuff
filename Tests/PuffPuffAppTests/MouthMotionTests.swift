import Foundation
import Testing

@testable import PuffPuffApp

struct MouthMotionTests {
    @Test func aPoutProjectsAndNarrowsWhileBlowingOpensAndEmptiesTheCheeks() {
        let peak = (1..<100).map { MouthMotion.expression(.pout, progress: Double($0) / 100) }.max { $0.pout < $1.pout }!
        #expect(peak.pout > 0.82 && peak.opening < 0.18)
        let ready = MouthMotion.expression(.blow, progress: 0.24)
        let opening = MouthMotion.expression(.blow, progress: 0.48)
        let release = MouthMotion.expression(.blow, progress: 0.70)
        #expect(ready.cheeks > 0.65 && ready.opening < 0.40 && ready.pout > 0.20)
        #expect(opening.opening > 0.94 && opening.cheeks < ready.cheeks && opening.pout > 0.05)
        #expect(release.opening > 0.35 && release.opening < opening.opening && release.cheeks < 0.05)
        for gesture in MouthMotion.Gesture.allCases {
            #expect(MouthMotion.expression(gesture, progress: 0) == .rest)
            #expect(MouthMotion.expression(gesture, progress: 1) == .rest)
            var previous = MouthPose.rest
            for i in 1...240 {
                let s = MouthMotion.expression(gesture, progress: Double(i) / 240)
                #expect((0...1).contains(s.pout) && (0...1).contains(s.opening) && (0...1).contains(s.cheeks))
                #expect(abs(s.opening - previous.opening) < 0.060 && abs(s.pout - previous.pout) < 0.05)
                previous = s
            }
        }
    }

    @Test func blowHasOneContinuousBreathWithOffsetCrestsAndASofterTail() {
        let samples = (0...240).map { MouthMotion.expression(.blow, progress: Double($0) / 240) }
        let peaks = samples.indices.filter { $0 > 0 && $0 < 240 && samples[$0].opening > samples[$0-1].opening && samples[$0].opening >= samples[$0+1].opening }
        #expect(peaks.count == 1)
        let cheekPeak = samples.indices.max { samples[$0].cheeks < samples[$1].cheeks }!
        let cornerPeak = samples.indices.max { samples[$0].pout < samples[$1].pout }!
        let lipPeak = peaks.first ?? 0
        #expect(cheekPeak + 12 < cornerPeak && cornerPeak + 20 < lipPeak)
        #expect(samples[lipPeak].pout > 0.10 && samples[lipPeak].cheeks > 0.12)
        let active = samples.indices.filter { samples[$0].opening > 0.20 }
        #expect(lipPeak - (active.first ?? 0) < (active.last ?? 0) - lipPeak)
        for i in 2..<samples.count {
            let acceleration = samples[i].opening - 2*samples[i-1].opening + samples[i-2].opening
            #expect(abs(acceleration) < 0.004)
        }
    }

    @Test func blowingKeepsSideCornersAttachedWithoutFormingAProjectingShelf() {
        let center = MouthGeometry.offset(at: [0.452,-0.054,0.004], opening: true)
        let corner = MouthGeometry.offset(at: [0.451,-0.054,0.055], opening: true)
        let floor = MouthGeometry.offset(at: [0.448,-0.086,0.004], opening: true)
        #expect(center.x > corner.x && center.x < 0.024 && corner.x < 0.016)
        #expect(floor.x > 0 && floor.y < 0 && floor.x < 0.024)
    }

    @Test func movingLipsAreLocalDoNotPullTheBellySeamAndMoveTheTexturedCavityWithTheRim() {
        let centerY: Float = -0.059
        for opening in [false, true] {
            for point: SIMD3<Float> in [
                [0.415, 0.028, 0.21], [0.445, -0.109, 0], [0.30, -0.21, 0], [0.12, 0.02, 0.48], [-0.42, -0.08, 0],
            ] {
                #expect(MouthGeometry.offset(at: point, opening: opening) == .zero)
            }
            let rim = MouthGeometry.offset(at: [0.454, centerY, 0.050], opening: opening)
            let cavity = MouthGeometry.offset(at: [0.416, centerY, 0.035], opening: opening)
            #expect(rim.x > 0 && cavity.x > 0 && rim.z < 0 && cavity.z < 0)
        }
        let lower: SIMD3<Float> = [0.435, -0.084, 0.004]
        let upper: SIMD3<Float> = [0.439, -0.031, 0.004]
        let poutHeight =
            (upper + MouthGeometry.offset(at: upper, opening: false)).y
            - (lower + MouthGeometry.offset(at: lower, opening: false)).y
        let openHeight =
            (upper + MouthGeometry.offset(at: upper, opening: true)).y
            - (lower + MouthGeometry.offset(at: lower, opening: true)).y
        #expect(poutHeight < 0.047 && openHeight > 0.060)
    }

    @Test func interruptionFadesFromVisibleShapeAndNoOverdueBlowPlaysAfterAHoldOrWake() {
        var motion = MouthMotion(seed: 22)
        var t = 0.0
        var shape = MouthPose.rest
        while t < 45 && max(shape.opening, shape.pout) < 0.75 {
            shape = motion.sample(at: t, enabled: true)
            t += 1.0 / 60
        }
        #expect(max(shape.opening, shape.pout) >= 0.75)
        let accepted = motion.sample(at: t, enabled: false)
        #expect(accepted == shape)
        let half = motion.sample(at: t + 0.09, enabled: false)
        #expect(max(half.opening, half.pout) < max(accepted.opening, accepted.pout))
        #expect(motion.sample(at: t + 0.20, enabled: false) == .rest)
        #expect(motion.sample(at: t + 32, enabled: false) == .rest)
        #expect(motion.sample(at: t + 33, enabled: true) == .rest)
        #expect(motion.sample(at: t + 34, enabled: true) == .rest)
    }

    @Test func liveSchedulingOffersBothShapesAndPreservesShortSwimCadenceWithoutTouch() {
        let rect = CGRect(x: 0, y: 0, width: 900, height: 610)
        for seed in UInt64(0)..<8 {
            var m = DesktopMotion(origin: rect.origin, limits: rect, at: 0, seed: seed)
            var pouts = false
            var blows = false
            var swims = false
            var turns = false
            var bothCheeks = false
            for i in 0...4800 {
                let t = Double(i) / 24
                m.advance(at: t, contactPose: nil)
                let jaw = m.appearance.mouth
                pouts = pouts || jaw.pout > 0.85
                blows = blows || jaw.opening > 0.84
                bothCheeks = bothCheeks || (jaw.cheeks > 0.20 && m.appearance.pose.cheekPuff > 0.25)
                swims = swims || m.activity == .swim
                turns = turns || m.activity == .turn
            }
            #expect(pouts && blows && swims && turns && !bothCheeks)
        }
    }

    @Test func touchesDoNotRewindTheMouthOrReseedTheBodyWhenAVisiblePoutIsInterrupted() {
        let rect = CGRect(x: 0, y: 0, width: 900, height: 600)
        var m = DesktopMotion(origin: rect.origin, limits: rect, at: 0, seed: 12)
        var t = 0.0
        while t < 140 && m.appearance.mouth.pout < 0.86 {
            m.advance(at: t, contactPose: nil)
            t += 1.0 / 60
        }
        let before = m.appearance
        #expect(before.mouth.pout > 0.85)
        let accepted = m.interrupt()
        #expect(accepted && m.appearance == before)
        m.advance(at: t, contactPose: before.pose)
        #expect(m.appearance.mouth == before.mouth && m.appearance.hoverX == before.hoverX)
        m.advance(at: t + 0.23, contactPose: before.pose)
        #expect(m.appearance.mouth == .rest && m.appearance.origin == before.origin)
    }
}
