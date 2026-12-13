import Foundation
import PuffPuffInteraction
import Testing

@Suite struct BellySquishTests {
    private static func sample(_ t: Double, _ x: Double, _ y: Double = 0.4, id: Int = 7) -> TouchSnapshot {
        TouchSnapshot(uptime: t, contact: TouchContact(identity: id, x: x, y: y))
    }
    private static func stroke(_ s: inout BellySquishSession, at start: Double = 0, id: Int = 7) -> Int {
        var pulses = 0
        for i in 0...20 {
            if s.consume(sample(start + Double(i) * 0.02, 0.42 + Double(i) * 0.004, id: id), isVisibleBelly: true) { pulses += 1 }
        }
        return pulses
    }

    @Test func staticJitterAndFastJumpsNeverMoveOrPulse() {
        var s = BellySquishSession()
        for i in 0...100 {
            let t = Double(i) * 0.016
            let x = i < 40 ? 0.5 : (i.isMultiple(of: 2) ? 0.502 : 0.498)
            let fired21 = s.consume(Self.sample(t, x), isVisibleBelly: true)
            #expect(!fired21)
            #expect(s.pose(at: t) == .rest)
        }
        for i in 1...24 {
            let t = 1.60 + Double(i) * 0.016
            let fired26 = s.consume(Self.sample(t, i.isMultiple(of: 2) ? 0.52 : 0.58), isVisibleBelly: true)
            #expect(!fired26)
            #expect(s.pose(at: t) == .rest)
        }
    }

    @Test func slowTravelStartsBeforeHapticAndPermitsOnlyOneForTheWholeHold() {
        var s = BellySquishSession(), firstPose: Double?, pulses = 0, pulseTime: Double?
        for i in 0...150 {
            let t = Double(i) * 0.016
            if s.consume(Self.sample(t, 0.41 + 0.09 * t), isVisibleBelly: true) { pulses += 1; pulseTime = t }
            let p = s.pose(at: t)
            if p.compression > 0 && firstPose == nil { firstPose = t }
            #expect(abs(p.tail + 0.4 * p.skew) < 0.00001)
        }
        #expect((firstPose ?? 1) < 0.16)
        #expect((firstPose ?? 1) < (pulseTime ?? 0))
        #expect(pulses == 1)
        #expect(s.pose(at: 2.4).compression > 0.4)
        #expect(s.pose(at: 3.0) == .rest) // input disappears: no phantom rubbing
    }

    @Test func coherentVerticalIsADentNotAnInventedSidePullAndReversalsSwitchSides() {
        var s = BellySquishSession()
        for i in 0...20 {
            _ = s.consume(Self.sample(Double(i) * 0.02, 0.5, 0.4 + Double(i) * 0.004), isVisibleBelly: true)
        }
        #expect(s.pose(at: 0.4).compression > 0.45)
        #expect(abs(s.pose(at: 0.4).skew) < 0.001)
        s.cancel()
        #expect(Self.stroke(&s) == 1)
        #expect(s.pose(at: 0.40).skew > 0.40)
        for i in 1...16 {
            let fired58 = s.consume(Self.sample(0.40 + Double(i) * 0.02, 0.5 - Double(i) * 0.004), isVisibleBelly: true)
            #expect(!fired58)
        }
        let p = s.pose(at: 0.72)
        #expect(p.skew < -0.4 && p.tail > 0.15 && p.compression > 0.4)
    }

    @Test func releaseIsSilentContinuousAndCrossesNeutralOnceThenSleeps() {
        var s = BellySquishSession()
        _ = Self.stroke(&s)
        let last = s.pose(at: 0.41)
        let fired68 = s.consume(.init(uptime: 0.41, end: .released), isVisibleBelly: true)
        #expect(!fired68)
        #expect(s.pose(at: 0.41) == last)
        var crossed = false, smallest = 0.0
        for i in 1...440 {
            let p = s.pose(at: 0.41 + Double(i) * 0.001)
            if p.compression < 0 { crossed = true }
            if crossed { #expect(p.compression <= 0) }
            #expect(abs(p.skew) <= 1 && abs(p.tail) <= 0.4)
            #expect(p.breath >= 0 && p.breath < 0.3)
            smallest = min(smallest, p.compression)
        }
        #expect(smallest < -0.04 && smallest > -0.28)
        #expect(s.pose(at: 1.0) == .rest)
        let fired81 = s.consume(.init(uptime: 0.92, end: .released), isVisibleBelly: true)
        #expect(!fired81)
        #expect(Self.stroke(&s, at: 1) == 1)
    }

    @Test func offBellyBirthOcclusionAndIdentitySwitchCannotAcquireMidstroke() {
        var s = BellySquishSession()
        let fired87 = s.consume(Self.sample(0, 0.4), isVisibleBelly: false)
        #expect(!fired87)
        #expect(Self.stroke(&s, at: 0.1) == 0 && s.pose(at: 0.5) == .rest)
        _ = s.consume(.init(uptime: 0.51, end: .released), isVisibleBelly: false)
        #expect(Self.stroke(&s, at: 1) == 1)
        let fired91 = s.consume(Self.sample(1.42, 0.50), isVisibleBelly: false)
        #expect(!fired91)
        #expect(s.pose(at: 1.42) == .rest)
        #expect(Self.stroke(&s, at: 1.45) == 0 && s.pose(at: 1.85) == .rest)
        _ = s.consume(.init(uptime: 1.9, end: .cancelled), isVisibleBelly: false)
        #expect(Self.stroke(&s, at: 2) == 1)
        let fired96 = s.consume(Self.sample(2.42, 0.51, id: 9), isVisibleBelly: true)
        #expect(!fired96)
        #expect(Self.stroke(&s, at: 2.44, id: 9) == 0 && s.pose(at: 2.84) == .rest)
        _ = s.consume(.init(uptime: 2.9, end: .released), isVisibleBelly: true)
        #expect(s.pose(at: 2.95) == .rest)
    }

    @Test func cancellationIncludingDuringTheReboundResetsWithoutAnyAftereffect() {
        var s = BellySquishSession()
        _ = Self.stroke(&s)
        let fired105 = s.consume(.init(uptime: 0.41, end: .cancelled), isVisibleBelly: true)
        #expect(!fired105)
        #expect(s.pose(at: 0.43) == .rest)
        _ = Self.stroke(&s, at: 1)
        _ = s.consume(.init(uptime: 1.42, end: .released), isVisibleBelly: true)
        #expect(s.pose(at: 1.51) != .rest)
        s.cancel()
        #expect(s.pose(at: 1.52) == .rest)
        let fired112 = s.consume(Self.sample(.nan, 0.6), isVisibleBelly: true)
        #expect(!fired112)
        #expect(s.pose(at: .infinity) == .rest)
    }

    @Test func nativeStillButtonKeepsItsLocalDentAndSpringsFromSameDisplayedShape() {
        var s=BellySquishSession()
        let p=SIMD3<Double>(0.34,-0.24,0.10)
        let requested=s.consume(Self.sample(0,0.4),isVisibleBelly:true,surfacePoint:p,nativeButton:true)
        #expect(!requested)
        let held=s.pose(at:1.4)
        #expect(held.compression>0.25 && held.surfacePoint==p)
        #expect(s.pose(at:1.9)==held)
        let released=s.consume(.init(uptime:1.9,end:.released),isVisibleBelly:true)
        #expect(!released)
        #expect(s.pose(at:1.9)==held)
        #expect(s.pose(at:2.135).compression < -0.045)
        let repeated=s.consume(.init(uptime:2.14,end:.released),isVisibleBelly:false)
        #expect(!repeated)
        #expect(s.pose(at:2.15).compression<0)
        #expect(s.pose(at:2.46) == .rest)
    }
    @Test func verifiedStationaryPadKeepsDentAtTheFishNotPadPositionThenExpiresWithoutInput() {
        var s=BellySquishSession(), pulses=0
        for i in 0...45 {
            let t=Double(i)*0.02, k=min(1,Double(i)/18)
            let p=SIMD3<Double>(0.36,-0.21,0.10-k*0.17)
            if s.consume(Self.sample(t,0.40+0.07*k),isVisibleBelly:true,surfacePoint:p) {pulses+=1}
        }
        let held=s.pose(at:0.90)
        #expect(pulses==1 && held.compression>0.35)
        #expect(abs(held.surfacePoint.z + 0.07)<0.001)
        #expect(s.pose(at:1.25) == .rest)
        let cancel=s.consume(.init(uptime:1.3,end:.cancelled),isVisibleBelly:false)
        #expect(!cancel && s.pose(at:1.32) == .rest)
    }
}
