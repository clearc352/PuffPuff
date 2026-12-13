import PuffPuffInteraction
import Testing

@testable import PuffPuffApp

struct IdleAccentsTests {
    @Test func firstLookIsReadableWithinTwoSecondsAndIndependentOfBreathingAndBlinking() {
        var signs = Set<Int>()
        for seed in UInt64(0)..<16 {
            var accents = IdleAccents(seed: seed)
            var peak = PetPose.rest
            for frame in 0...60 {
                let pose = accents.sample(at: 2_000 + Double(frame) / 30, enabled: true)
                if abs(pose.gaze) > abs(peak.gaze) { peak = pose }
                #expect(pose.breathing == 0 && pose.eyelidClosure == 0)
                #expect(pose.bellyCompression == 0)
            }
            #expect(abs(peak.gaze) > 0.75)
            signs.insert(peak.gaze < 0 ? -1 : 1)
        }
        #expect(signs == [-1, 1])
    }

    @Test func twoMinutesIncludeDistinctGesturesAndQuietFramesWithRepeatableTiming() {
        var accents = IdleAccents(seed: 0xF177)
        var replay = IdleAccents(seed: 0xF177)
        var look = false
        var cheek = false
        var positiveFin = false
        var negativeFin = false
        var quietFrames = 0
        for frame in 0...3600 {
            let t = Double(frame) / 30
            let pose = accents.sample(at: t, enabled: true)
            #expect(pose == replay.sample(at: t, enabled: true))
            if abs(pose.gaze) > 0.75 && abs(pose.lean) > 0.5 { look = true }
            if pose.cheekPuff > 0.7 { cheek = true }
            if pose.finDeflection > 0.76 { positiveFin = true }
            if pose.finDeflection < -0.42 { negativeFin = true }
            if pose == .rest { quietFrames += 1 }
        }
        #expect(look && cheek && positiveFin && negativeFin)
        #expect(quietFrames > 1800)
    }

    @Test func disableFadesFromVisiblePoseAndElapsedActionsDoNotReplay() {
        var accents = IdleAccents(seed: 3)
        var t = 0.0
        var visible = accents.sample(at: t, enabled: true)
        while abs(visible.gaze) < 0.5 && t < 2 {
            t += 1.0 / 30
            visible = accents.sample(at: t, enabled: true)
        }
        #expect(abs(visible.gaze) > 0.45)
        #expect(accents.sample(at: t, enabled: false) == visible)
        let mid = accents.sample(at: t + 0.09, enabled: false)
        #expect(abs(mid.gaze) > 0 && abs(mid.gaze) < abs(visible.gaze))
        #expect(accents.sample(at: t + 0.20, enabled: false) == .rest)
        #expect(accents.sample(at: t + 90, enabled: true) == .rest)
        #expect(accents.sample(at: t + 91, enabled: true) == .rest)
    }
}
