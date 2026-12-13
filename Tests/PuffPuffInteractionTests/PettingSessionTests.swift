import PuffPuffInteraction
import Testing

@Suite
struct PettingSessionTests {
    private struct Trial {
        var session: PettingSession
        let generation: UInt64
        let monitorsStream: Bool
        var haptics: [PettingHaptic] = []

        init(monitorsStream: Bool = true, collectsStrokeDiagnostics: Bool = false) {
            var session = PettingSession()
            self.generation = session.start(collectingStrokeDiagnostics: collectsStrokeDiagnostics)
            self.session = session
            self.monitorsStream = monitorsStream
        }

        @discardableResult
        mutating func touch(
            _ time: Double, x: Double = 0.4, id: Int = 1, inside: Bool = true
        ) throws -> PettingSession.Frame {
            let contact = try #require(TouchContact(identity: id, x: x, y: 0.4))
            let accepted = session.receive(
                TouchSnapshot(uptime: time, contact: contact), in: generation, isWithinPettingRegion: inside)
            #expect(accepted)
            return frame(time, inside: inside)
        }

        @discardableResult
        mutating func end(
            _ time: Double, _ end: TouchSnapshot.End = .released, inside: Bool = true,
            allowsTap: Bool = true, releasePosition: SIMD2<Double>? = nil, hitHorizontal: Double = 0
        ) -> PettingSession.Frame {
            let accepted = session.receive(
                TouchSnapshot(uptime: time, end: end, allowsTap: allowsTap, releasePosition: releasePosition),
                in: generation, isWithinPettingRegion: inside, hitHorizontal: hitHorizontal)
            #expect(accepted)
            return frame(time, inside: inside)
        }

        @discardableResult
        mutating func frame(
            _ time: Double, inside: Bool = true, allowsContactFeedback: Bool = true
        ) -> PettingSession.Frame {
            let frame = session.frame(
                at: time, monitoringContactTimeout: monitorsStream, isWithinPettingRegion: inside,
                allowsContactFeedback: allowsContactFeedback)
            if let haptic = frame.haptic { haptics.append(haptic) }
            return frame
        }
    }

    @Test
    func startsOnlyOnRequestAndRejectsSamplesFromOldSessions() throws {
        var session = PettingSession()
        let contact = try #require(TouchContact(identity: 1, x: 0.1, y: 0.2))
        let touch = TouchSnapshot(uptime: 1, contact: contact)
        let acceptedWhileIdle = session.receive(touch, in: 1)
        #expect(!acceptedWhileIdle)
        #expect(session.frame(at: 1).pose == .rest)

        let first = session.start()
        #expect(session.start() == first)
        let acceptedWhileActive = session.receive(touch, in: first)
        #expect(acceptedWhileActive)
        session.stop()
        let acceptedAfterStop = session.receive(touch, in: first)
        #expect(!acceptedAfterStop)

        let second = session.start()
        #expect(second != first)
        let acceptedFromOldSession = session.receive(touch, in: first)
        let acceptedFromNewSession = session.receive(touch, in: second)
        #expect(!acceptedFromOldSession)
        #expect(acceptedFromNewSession)
    }

    @Test
    func slowStrokeRelaxesOnceAndLiftPreservesPoseBeforeSettling() throws {
        var trial = Trial()
        let initial = try trial.touch(0, x: 0.1)
        #expect(initial.gesture == .contact)
        var previousClosure = 0.0
        for index in 1...60 {
            let time = Double(index) * 0.025
            let frame = try trial.touch(time, x: 0.1 + Double(index) * 0.008)
            #expect((0...1).contains(frame.pose.eyelidClosure))
            #expect(frame.pose.eyelidClosure >= previousClosure)
            previousClosure = frame.pose.eyelidClosure
        }

        let relaxed = trial.frame(1.50)
        #expect(relaxed.gesture == .slowStroke)
        #expect(relaxed.pose.eyelidClosure > 0.55)
        #expect(relaxed.pose.lean > 0)
        #expect(trial.haptics == [.relaxed])

        let lift = trial.end(1.51)
        #expect(lift.gesture == .releasing)
        #expect(lift.pose == relaxed.pose)
        let halfway = trial.frame(1.81)
        #expect(halfway.pose.eyelidClosure > 0)
        #expect(halfway.pose.eyelidClosure < lift.pose.eyelidClosure)
        let settled = trial.frame(2.12)
        #expect(settled.gesture == .idle)
        #expect(settled.pose == .rest)
        #expect(!settled.needsUpdates)
        #expect(trial.haptics == [.relaxed])
    }

    @Test
    func aNewTouchContinuesFromTheVisibleReleasePose() throws {
        var trial = Trial()
        for index in 0...18 {
            try trial.touch(Double(index) * 0.025, x: 0.2 + Double(index) * 0.009)
        }
        trial.end(0.46)
        let recovering = trial.frame(0.55)
        let touched = try trial.touch(0.55, x: 0.32, id: 2)
        #expect(touched.gesture == .contact)
        #expect(touched.pose == recovering.pose)
    }

    @Test
    func missingReleaseInvalidatesTheSessionAndSettles() throws {
        var trial = Trial()
        for index in 0...20 {
            try trial.touch(Double(index) * 0.025, x: 0.2 + Double(index) * 0.009)
        }

        let timeout = trial.frame(1.26)
        #expect(timeout.didLoseContact)
        #expect(timeout.gesture == .releasing)
        #expect(timeout.haptic == nil)
        #expect(trial.session.generation == nil)
        let late = try #require(TouchContact(identity: 1, x: 0.7, y: 0.4))
        let acceptedLate = trial.session.receive(TouchSnapshot(uptime: 1.27, contact: late), in: trial.generation)
        #expect(!acceptedLate)
        #expect(trial.frame(1.90).pose == .rest)
        #expect(trial.session.start() != trial.generation)
    }

    @Test
    func backgroundGapQuarantinesOnlyThatFingerAndDoesNotRestartSource() throws {
        var s = PettingSession()
        let g = s.start(), first = try #require(TouchContact(identity: 1, x: 0.35, y: 0.44))
        let received = s.receive(.init(uptime: 1, contact: first), in: g, isWithinPettingRegion: false)
        #expect(received)
        let expired = s.frame(at: 1.8, preservesConsumerOnContactGap: true)
        #expect(expired.didLoseContact && expired.haptic == nil && s.generation == g)
        // Normally the owner filters a quarantined finger; the underlying recognizer also refuses it.
        _ = s.receive(.init(uptime: 1.9, contact: first), in: g)
        #expect(!s.hasActiveContact)
        _ = s.receive(.init(uptime: 2, end: .released), in: g)
        _ = s.receive(.init(uptime: 2.1, contact: first), in: g)
        #expect(s.hasActiveContact && s.generation == g)
    }

    @Test
    func grabCancelsOutsideSampleEvenAtIdenticalTimestamp() throws {
        var s = PettingSession()
        let g = s.start(), finger = try #require(TouchContact(identity: 4, x: 0.43, y: 0.4))
        _ = s.receive(.init(uptime: 4, contact: finger), in: g, isWithinPettingRegion: false)
        #expect(!s.hasActiveContact)
        s.quarantineCurrentContact(at: 4)
        let drag = s.frame(at: 7.5, preservesConsumerOnContactGap: true)
        #expect(!drag.didLoseContact && drag.haptic == nil && s.generation == g)
    }

    @Test
    func outsideMotionKeepsTheRawSessionAliveWithoutFeedback() throws {
        var trial = Trial()
        for index in 0...20 {
            let time = Double(index) * 0.05
            let frame = try trial.touch(time, x: 0.2 + Double(index) * 0.01, inside: false)
            #expect(frame.pose == .rest)
            #expect(!frame.didLoseContact)
            #expect(frame.needsUpdates)
        }
        #expect(trial.session.generation == trial.generation)
        #expect(trial.haptics.isEmpty)
        #expect(trial.frame(1.8, inside: false).didLoseContact)
    }

    @Test
    func crossingTheRegionRequiresFreshMotionAndPreservesTheContactBudget() throws {
        var trial = Trial()
        for index in 0...24 {
            try trial.touch(Double(index) * 0.025, x: 0.22 + Double(index) * 0.008)
        }
        #expect(trial.haptics == [.relaxed])
        #expect(trial.frame(0.61, inside: false).gesture == .releasing)
        try trial.touch(0.62, x: 0.42, inside: false)
        let firstInside = try trial.touch(0.65, x: 0.42)
        #expect(firstInside.gesture == .contact)
        for index in 1...38 {
            try trial.touch(0.65 + Double(index) * 0.025, x: 0.42 + Double(index) * 0.008)
        }
        #expect(trial.frame(1.60).gesture == .slowStroke)
        #expect(trial.haptics == [.relaxed])
    }

    @Test
    func shortReversalsCanSustainKneadingButJitterStillAllowsHolding() throws {
        var kneading = Trial()
        try kneading.touch(0)
        for index in 1...20 {
            let x = index.isMultiple(of: 2) ? 0.4 : 0.409
            try kneading.touch(Double(index) * 0.025, x: x)
        }
        #expect(kneading.frame(0.50).gesture == .slowStroke)
        #expect(kneading.haptics == [.relaxed])

        var holding = Trial()
        try holding.touch(0)
        for index in 1...20 {
            let x = index.isMultiple(of: 2) ? 0.397 : 0.403
            try holding.touch(Double(index) * 0.025, x: x)
        }
        #expect(holding.frame(0.50).gesture == .hold)
        #expect(holding.haptics == [.settled])
    }

    @Test
    func fastStrokeStaysQuietAndSlowingBlendsBackIntoRelaxation() throws {
        var trial = Trial()
        var x = 0.1
        try trial.touch(0, x: x)
        for index in 1...12 {
            x += 0.032
            try trial.touch(Double(index) * 0.025, x: x)
        }
        let quick = trial.frame(0.30)
        #expect(quick.gesture == .quickStroke)
        #expect(quick.pose.eyelidClosure < 0.10)
        #expect(trial.haptics.isEmpty)

        for index in 13...15 {
            x += 0.008
            let frame = try trial.touch(Double(index) * 0.025, x: x)
            #expect(frame.gesture == .quickStroke)
        }
        for index in 16...36 {
            x += 0.008
            try trial.touch(Double(index) * 0.025, x: x)
        }
        let slow = trial.frame(0.90)
        #expect(slow.gesture == .slowStroke)
        #expect(slow.pose.eyelidClosure > 0.55)
        #expect(trial.haptics == [.relaxed])
    }

    @Test
    func strokeDiagnosticsSeparateLowSpeedFromAnInterruptedQuickCandidate() throws {
        var trial = Trial(collectsStrokeDiagnostics: true)
        try trial.touch(0, x: 0.2)
        for index in 1...8 {
            try trial.touch(Double(index) * 0.025, x: 0.2 + Double(index) * 0.008)
        }
        let slow = try #require(trial.session.strokeDiagnostics)
        #expect(slow.bellySamples == 9)
        #expect(slow.qualifiedSteps > 0)
        #expect(abs(slow.peakFilteredSpeed - 0.32) < 0.001)
        #expect(slow.quickCandidates == 0)
        trial.end(0.21)

        try trial.touch(1, x: 0.2)
        for index in 1...4 {
            try trial.touch(1 + Double(index) * 0.025, x: 0.2 + Double(index) * 0.032)
        }
        trial.frame(1.11, inside: false)
        try trial.touch(1.12, x: 0.36, inside: false)
        let interrupted = try #require(trial.session.strokeDiagnostics)
        #expect(interrupted.bellySamples == 14)
        #expect(interrupted.bellyExits == 1)
        #expect(interrupted.bellyExitsDuringCandidate == 1)
        #expect(abs(interrupted.maxExcursion - 0.128) < 0.001)
        #expect(abs(interrupted.maxContinuousTravel - 0.128) < 0.001)
        #expect(abs(interrupted.longestBellyContact - 0.20) < 0.001)
        #expect(abs(interrupted.peakFilteredSpeed - 1.28) < 0.001)
        #expect(interrupted.quickCandidates == 1)
        #expect(abs(interrupted.longestQuickCandidate - 0.075) < 0.001)
        #expect(interrupted.quickEntries == 0)
    }

    @Test
    func strokeDiagnosticsCountClassifierEntriesAndResetForTheNextSession() throws {
        var trial = Trial(collectsStrokeDiagnostics: true)
        try trial.touch(0, x: 0.2)
        try trial.touch(0.010, x: 0.3)
        for index in 1...12 {
            try trial.touch(0.010 + Double(index) * 0.025, x: 0.3 + Double(index) * 0.032)
        }
        #expect(trial.frame(0.31).gesture == .quickStroke)
        try trial.touch(0.32, x: 0.70, inside: false)
        trial.session.stop()
        let finished = try #require(trial.session.strokeDiagnostics)
        #expect(finished.tooFastSteps == 1)
        #expect(finished.quickCandidates == 1)
        #expect(finished.quickEntries == 1)
        #expect(finished.longestQuickCandidate >= PettingSession.StrokeDiagnostics.enterDuration)
        #expect(finished.bellyExits == 1)
        #expect(finished.bellyExitsDuringCandidate == 0)
        _ = trial.session.start(collectingStrokeDiagnostics: true)
        #expect(trial.session.strokeDiagnostics?.bellySamples == 0)
        trial.session.stop()
        _ = trial.session.start()
        #expect(trial.session.strokeDiagnostics == nil)
    }

    @Test
    func aShortTapReboundsOnlyAfterConfirmedInRegionRelease() throws {
        var trial = Trial(monitorsStream: false)
        #expect(try trial.touch(0).gesture == .contact)
        #expect(trial.frame(0.08).gesture == .contact)
        #expect(trial.end(0.12, hitHorizontal: 4).gesture == .tap)
        let compressed = trial.frame(0.19)
        #expect((0.15...0.23).contains(compressed.pose.bellyCompression))
        #expect(compressed.pose.eyelidClosure > 0.60)
        #expect((0.50...0.58).contains(compressed.pose.gaze))
        #expect(compressed.pose.lean < 0)
        #expect(trial.frame(0.274).pose.cheekPuff > 0.6)
        #expect(trial.frame(0.40).pose == .rest)
        #expect(trial.haptics.isEmpty)

        try trial.touch(0.50)
        #expect(trial.end(0.62, inside: false).gesture != .tap)
        try trial.touch(0.70)
        #expect(trial.end(0.82, allowsTap: false).gesture != .tap)
        try trial.touch(1.00)
        #expect(trial.end(1.04).gesture != .tap)
        try trial.touch(1.20)
        #expect(trial.end(1.42).gesture != .tap)
    }

    @Test
    func aTapRequiresLimitedTravelIncludingTheTerminalPosition() throws {
        var trial = Trial(monitorsStream: false)
        try trial.touch(0)
        #expect(trial.end(0.12, releasePosition: SIMD2(0.44, 0.4)).gesture != .tap)
        try trial.touch(0.30)
        #expect(trial.end(0.42, releasePosition: SIMD2(.nan, 0.4)).gesture != .tap)
        try trial.touch(0.60)
        #expect(trial.end(0.72, releasePosition: SIMD2(0.409, 0.4)).gesture == .tap)
    }

    @Test
    func cancellationKeepsTheGestureDisarmedUntilConfirmedEmpty() throws {
        var trial = Trial()
        try trial.touch(0.01)
        #expect(trial.end(0.10, .cancelled).gesture != .tap)
        for index in 0...10 {
            let frame = try trial.touch(0.12 + Double(index) * 0.05, id: 2)
            #expect(frame.gesture == .idle)
        }
        #expect(trial.end(0.65, allowsTap: false).gesture == .idle)
        try trial.touch(0.70, id: 3)
        #expect(trial.end(0.83).gesture == .tap)
        #expect(trial.haptics.isEmpty)
    }

    @Test
    func stationaryRawHoldRequiresFreshContinuousEvidence() throws {
        var trial = Trial()
        try trial.touch(0.01)
        #expect(trial.frame(0.49).gesture == .contact)
        #expect(trial.haptics.isEmpty)
        for index in 0...10 {
            try trial.touch(0.52 + Double(index) * 0.05)
        }
        let held = trial.frame(1.03)
        #expect(held.gesture == .hold)
        #expect(trial.haptics == [.settled])
        #expect(trial.end(1.04).gesture == .releasing)
    }

    @Test
    func publicHoldAllowsSparseEventsAndUsesTheSameHapticBudget() throws {
        var trial = Trial(monitorsStream: false)
        try trial.touch(0.01, x: 0.10)
        #expect(trial.frame(0.40).gesture == .contact)
        #expect(trial.frame(0.47).gesture == .hold)
        #expect(trial.haptics == [.settled])
        let continuing = trial.frame(1.02)
        #expect(continuing.pose.eyelidClosure > 0.65)
        #expect(continuing.pose.bellyCompression > 0.30)

        try trial.touch(1.04, x: 0.102)
        for index in 1...35 {
            try trial.touch(1.04 + Double(index) * 0.025, x: 0.102 + Double(index) * 0.008)
        }
        #expect(trial.frame(1.92).gesture == .slowStroke)
        #expect(trial.haptics == [.settled])
    }

    @Test
    func aPauseAfterMovingDoesNotBecomeAHold() throws {
        var trial = Trial()
        try trial.touch(0.0, x: 0.2)
        #expect(try trial.touch(0.05, x: 0.22).gesture == .slowStroke)
        for index in 2...15 {
            let frame = try trial.touch(Double(index) * 0.05, x: 0.22)
            #expect(frame.gesture == .slowStroke)
        }
        #expect(trial.haptics.isEmpty)
    }

    @Test
    func globalHapticIntervalSuppressesAnEventAndDoesNotReplayIt() throws {
        var trial = Trial(monitorsStream: false)
        try trial.touch(0.0)
        #expect(trial.frame(0.46).haptic == .settled)
        trial.end(0.47)
        try trial.touch(0.50, id: 2)
        #expect(trial.frame(0.97).gesture == .hold)
        #expect(trial.frame(1.25).haptic == nil)
        trial.end(1.26)
        try trial.touch(1.30, id: 3)
        #expect(trial.frame(1.80).haptic == .settled)
        #expect(trial.haptics == [.settled, .settled])
    }

    @Test
    func suppressedContactFeedbackKeepsThePoseAndHasNoDeferredPulse() throws {
        var trial = Trial(monitorsStream: false)
        try trial.touch(0.0)
        #expect(trial.frame(0.46, allowsContactFeedback: false).gesture == .hold)
        #expect(trial.frame(1.0).pose.eyelidClosure > 0.65)
        #expect(trial.haptics.isEmpty)
    }

    @Test
    func rejectsInvalidCoordinatesAndRepeatedOrReversedTimestamps() throws {
        #expect(TouchContact(identity: 1, x: .nan, y: 0.5) == nil)
        let clamped = try #require(
            TouchContact(identity: 1, x: -0.1, y: 1.1, pressure: .infinity, majorAxis: -1))
        #expect(clamped.x == 0)
        #expect(clamped.y == 1)
        #expect(clamped.pressure == nil)
        #expect(clamped.majorAxis == nil)

        var trial = Trial()
        try trial.touch(10)
        for time in [10, 9.9, .infinity] {
            let accepted = trial.session.receive(TouchSnapshot(uptime: time, end: .released), in: trial.generation)
            #expect(!accepted)
        }
        #expect(trial.frame(10.1).gesture == .contact)
        #expect(trial.frame(10.8).didLoseContact)
        #expect(trial.haptics.isEmpty)
    }
}
