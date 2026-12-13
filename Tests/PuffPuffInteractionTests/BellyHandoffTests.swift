import Foundation
import Testing
@testable import PuffPuffInteraction

struct BellyHandoffTests {
    private let anchor = SIMD3<Float>(0.23, -0.18, 0.05)

    private func lifted(_ full: Bool, _ side: Double) -> (BellyTickleSession, Double) {
        var b = BellyTickleSession(revealOnLift: true)
        let n = full ? 235 : 173
        for i in 0...n {
            let t = Double(i) / 60
            let c = TouchContact(identity: 1, x: 0.5 + side * 0.03 * sin(8*t), y: 0.5)
            b.consume(.init(uptime: t, contact: c), verifiedRaw: true, surface: anchor)
        }
        let t = Double(n+1) / 60
        #expect(b.presentation.pending == full)
        b.consume(.init(uptime: t, end: .released), verifiedRaw: true)
        return (b, t)
    }

    @Test func retouchKeepsThePublishedPoseThenSettlesWithoutReplaying() throws {
        for side in [-1.0, 1.0] {
            for full in [true, false] {
                let (source, lift) = lifted(full, side)
                let ages: [Double] = full ? [0.40, 0.95, 1.86, 2.50, 3.18, 3.45, 3.68] : [0.02, 0.32, 0.86, 1.08]
                for age in ages {
                    for dt in [1.0/30, 1.0/60, 1.0/120] {
                        var b = source
                        let shown = b.frame(at: lift + age)
                        #expect(shown.anchor == anchor && shown.isRevealing == full)
                        let t = lift + age + dt
                        b.takeOver(shown, at: t)
                        let acquired = b.displayedFrame(at: t, protectingContact: true)
                        var expected = shown
                        expected.isRevealing = false
                        #expect(acquired == expected)
                        #expect(!b.presentation.pending && b.presentation.beganAt == nil && b.seconds == 0 && b.turns == 0)
                        let held = b.displayedFrame(at: t + 0.45, protectingContact: true)
                        #expect(held.roll == shown.roll && held.body(.neutral) == shown.body(.neutral))
                        #expect(held.left == 0 && held.right == 0 && held.lids == 0 && held.open == 0)
                        let release = t + 0.7
                        var prev = b.displayedFrame(at: release, protectingContact: false)
                        #expect(held == prev)
                        var smooth = true, u = 0.0, frame = 0
                        while u < 1.25 {
                            // Alternate cadence with occasional missing and repeated display samples.
                            frame += 1
                            let step = dt * (frame % 11 == 0 ? 2 : 1)
                            u += step
                            let now = b.displayedFrame(at: release + u, protectingContact: false)
                            if frame % 7 == 0 {
                                let again = b.displayedFrame(at: release + u, protectingContact: false)
                                smooth = smooth && again == now
                            }
                            smooth = smooth && !now.isRevealing && abs(now.roll) <= abs(prev.roll) + 1e-10
                                && abs(now.roll - prev.roll) <= 2.26 * step
                                && abs(now.inflation - prev.inflation) <= 1.75 * step
                                && abs(now.pitch - prev.pitch) <= 1.60 * step
                            prev = now
                        }
                        #expect(smooth && prev == .rest && !b.hasHandoff)
                        #expect(b.awardTime == source.awardTime)
                        if full {
                            let credit = try #require(b.awardTime)
                            #expect(b.cooling(at: credit+29.99) && !b.cooling(at: credit+30.01))
                        } else { #expect(b.awardTime == nil) }
                    }
                }
            }
        }
    }

    @Test func hardInterruptionErasesTheBridgeAndCannotResurrectAStaleDraw() {
        for full in [false, true] {
            var (b, lift) = lifted(full, 1)
            let t = lift + (full ? 2.50 : 0.27)
            let last = b.frame(at: t)
            b.takeOver(last, at: t + 0.01)
            #expect(b.hasHandoff)
            b.interrupt()
            b.takeOver(last, at: t + 0.012)
            let drawn = b.displayedFrame(at: t + 0.013, protectingContact: true)
            #expect(drawn == .rest && !b.hasHandoff && b.cooling(at: t + 1) == full)
        }
    }

    @Test func repeatedAcquisitionNeverRewindsTheLandingOrAddsCredit() {
        var (b, lift) = lifted(true, -1)
        let start = lift + 2.5
        let shown = b.frame(at: start)
        b.takeOver(shown, at: start)
        _ = b.displayedFrame(at: start, protectingContact: false)
        let partial = b.displayedFrame(at: start + 0.45, protectingContact: false)
        #expect(abs(partial.roll) < abs(shown.roll) && abs(partial.roll) > 0.1)
        b.takeOver(partial, at: start + 0.46)
        for i in 0...60 {
            let t = start + 0.46 + Double(i) / 60
            let sample = TouchContact(identity: 7, x: 0.5 + 0.03*sin(t*8), y: 0.5)
            let earned = b.consume(.init(uptime: t, contact: sample), verifiedRaw: true, surface: anchor)
            let frame = b.displayedFrame(at: t, protectingContact: true)
            #expect(!earned && b.seconds == 0 && b.turns == 0 && !frame.isRevealing)
            #expect(frame.roll == partial.roll && frame.inflation == partial.inflation)
        }
        b.consume(.init(uptime: start + 1.47, end: .cancelled), verifiedRaw: false)
        let cancelled = b.displayedFrame(at: start + 1.47, protectingContact: false)
        #expect(cancelled == .rest && b.cooling(at: start + 1.47))
    }

    @Test func ordinaryUninterruptedRecoveryMatchesItsAuthoredFrames() {
        for full in [false, true] {
            var (b, t) = lifted(full, 1)
            for i in 0...245 {
                let time = t + Double(i)/60
                let current = b.frame(at: time)
                let shown = b.displayedFrame(at: time, protectingContact: false)
                #expect(current == shown && !b.hasHandoff)
            }
        }
    }
}
