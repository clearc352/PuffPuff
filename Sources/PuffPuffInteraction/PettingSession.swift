import Foundation

public struct TouchContact: Equatable, Sendable {
    public let identity: Int
    public let x: Double
    public let y: Double
    public let pressure: Double?
    public let majorAxis: Double?
    public let minorAxis: Double?

    public init?(
        identity: Int,
        x: Double,
        y: Double,
        pressure: Double? = nil,
        majorAxis: Double? = nil,
        minorAxis: Double? = nil
    ) {
        guard x.isFinite, y.isFinite else { return nil }
        self.identity = identity
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
        self.pressure = Self.reading(pressure)
        self.majorAxis = Self.reading(majorAxis)
        self.minorAxis = Self.reading(minorAxis)
    }

    private static func reading(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }
}

public struct TouchSnapshot: Sendable {
    public enum End: Equatable, Sendable {
        case released
        case cancelled
    }

    public let uptime: Double
    public let contact: TouchContact?
    public let end: End?
    public let allowsTap: Bool
    public let releasePosition: SIMD2<Double>?

    public init(uptime: Double, contact: TouchContact?) {
        self.uptime = uptime
        self.contact = contact
        self.end = contact == nil ? .released : nil
        self.allowsTap = contact == nil
        self.releasePosition = nil
    }

    public init(
        uptime: Double, end: End, allowsTap: Bool = true, releasePosition: SIMD2<Double>? = nil
    ) {
        self.uptime = uptime
        self.contact = nil
        self.end = end
        self.allowsTap = end == .released && allowsTap
        self.releasePosition = releasePosition
    }
}

public enum PettingGesture: String, Equatable, Sendable {
    case idle
    case contact
    case slowStroke
    case quickStroke
    case tap
    case hold
    case releasing
}

public enum PettingHaptic: String, Equatable, Sendable {
    case relaxed
    case settled
}

public struct PetPose: Equatable, Sendable {
    public let lean: Double
    public let gaze: Double
    public let finDeflection: Double
    public let eyelidClosure: Double
    public let bellyCompression: Double
    public let attention: Double
    public let breathing: Double
    public let cheekPuff: Double

    public static let rest = Self()

    public init(
        lean: Double = 0,
        gaze: Double = 0,
        finDeflection: Double = 0,
        eyelidClosure: Double = 0,
        bellyCompression: Double = 0,
        attention: Double = 0,
        breathing: Double = 0,
        cheekPuff: Double = 0
    ) {
        self.lean = lean
        self.gaze = gaze
        self.finDeflection = finDeflection
        self.eyelidClosure = eyelidClosure
        self.bellyCompression = bellyCompression
        self.attention = attention
        self.breathing = breathing
        self.cheekPuff = cheekPuff
    }

    package func withBreathing(_ value: Double) -> Self {
        Self(lean: lean, gaze: gaze, finDeflection: finDeflection, eyelidClosure: eyelidClosure,
             bellyCompression: bellyCompression, attention: attention, breathing: value, cheekPuff: cheekPuff)
    }

    package func interpolated(to target: Self, fraction: Double) -> Self {
        func blend(_ current: Double, _ next: Double) -> Double {
            current + (next - current) * fraction
        }
        return Self(
            lean: blend(lean, target.lean),
            gaze: blend(gaze, target.gaze),
            finDeflection: blend(finDeflection, target.finDeflection),
            eyelidClosure: blend(eyelidClosure, target.eyelidClosure),
            bellyCompression: blend(bellyCompression, target.bellyCompression),
            attention: blend(attention, target.attention),
            breathing: blend(breathing, target.breathing),
            cheekPuff: blend(cheekPuff, target.cheekPuff)
        )
    }
}

public struct PettingSession {
    // Input and animation use monotonic seconds. Travel and speed are relative
    // to the normalized input surface, rather than the model's hit coordinates.
    private static let motionGap = 0.16
    private static let contactTimeout = 0.75
    private static let motionStep = 0.004
    private static let motionSpeed = 0.025...4.0
    private static let strokeTravel = 0.012
    private static let kneadExcursion = 0.007
    private static let kneadTravel = 0.024
    private static let stationaryTravel = 0.018
    private static let tapTime = 0.06...0.18
    private static let holdTime = 0.45
    private static let freshContactAge = 0.12
    private static let relaxTime = 0.30
    private static let feedbackSpacing = 0.70
    private static let quickEnterSpeed = 0.95
    private static let quickExitSpeed = 0.65
    private static let quickEnterTime = 0.15
    private static let quickExitTime = 0.12

    public struct Frame: Sendable {
        public let pose: PetPose
        public let gesture: PettingGesture
        public let haptic: PettingHaptic?
        public let didLoseContact: Bool
        public let needsUpdates: Bool
    }

    package struct StrokeDiagnostics {
        package static let enterSpeed = PettingSession.quickEnterSpeed
        package static let enterDuration = PettingSession.quickEnterTime

        package fileprivate(set) var bellySamples = 0
        package fileprivate(set) var bellyExits = 0
        package fileprivate(set) var bellyExitsDuringCandidate = 0
        package fileprivate(set) var longestBellyContact = 0.0
        package fileprivate(set) var maxExcursion = 0.0
        package fileprivate(set) var maxContinuousTravel = 0.0
        package fileprivate(set) var validMotionSteps = 0
        package fileprivate(set) var tooFastSteps = 0
        package fileprivate(set) var qualifiedSteps = 0
        package fileprivate(set) var peakFilteredSpeed = 0.0
        package fileprivate(set) var quickCandidates = 0
        package fileprivate(set) var longestQuickCandidate = 0.0
        package fileprivate(set) var quickEntries = 0
    }

    private struct Segment {
        let beganAt: Double
        let origin: TouchContact
        var anchor: TouchContact
        var anchorTime: Double
        var continuousSince: Double
        var farthestTravel = 0.0
        var continuousTravel = 0.0
        var lastMotion: Double?
        var direction = 0.0
        var filteredSpeed = 0.0
        var slowSince: Double?
        var quickSince: Double?
        var gesture: PettingGesture = .contact

        init(at time: Double, contact: TouchContact) {
            beganAt = time
            origin = contact
            anchor = contact
            anchorTime = time
            continuousSince = time
        }

        var isQuickCandidate: Bool { quickSince != nil && gesture != .quickStroke }

        mutating func observe(
            _ contact: TouchContact, at time: Double, after priorTime: Double, diagnostics: inout StrokeDiagnostics?
        ) {
            farthestTravel = max(farthestTravel, hypot(contact.x - origin.x, contact.y - origin.y))
            if let maxExcursion = diagnostics?.maxExcursion {
                diagnostics?.maxExcursion = max(maxExcursion, farthestTravel)
            }
            if let longestContact = diagnostics?.longestBellyContact {
                diagnostics?.longestBellyContact = max(longestContact, time - beganAt)
            }
            if time - priorTime > PettingSession.motionGap {
                continuousSince = time
                clearVelocity()
                anchor = contact
                anchorTime = time
                return
            }

            let elapsed = time - anchorTime
            guard elapsed >= 0.001 else { return }
            if elapsed > PettingSession.motionGap {
                anchorTime = time
                anchor = contact
                return
            }
            let dx = contact.x - anchor.x
            let dy = contact.y - anchor.y
            let distance = hypot(dx, dy)
            guard distance >= PettingSession.motionStep else { return }
            anchorTime = time
            anchor = contact
            let speed = distance / elapsed
            guard PettingSession.motionSpeed.contains(speed) else {
                if speed > PettingSession.motionSpeed.upperBound { diagnostics?.tooFastSteps += 1 }
                clearVelocity()
                return
            }
            if let lastMotion, time - lastMotion > PettingSession.motionGap {
                clearVelocity()
            }
            lastMotion = time
            continuousTravel += distance
            diagnostics?.validMotionSteps += 1
            if let maxTravel = diagnostics?.maxContinuousTravel {
                diagnostics?.maxContinuousTravel = max(maxTravel, continuousTravel)
            }
            let isKneading =
                farthestTravel >= PettingSession.kneadExcursion
                && continuousTravel >= PettingSession.kneadTravel
            guard farthestTravel >= PettingSession.strokeTravel || isKneading else { return }

            let blend = 1 - exp(-elapsed / 0.075)
            direction += (dx / distance - direction) * blend
            filteredSpeed += (speed - filteredSpeed) * (filteredSpeed == 0 ? 1 : blend)
            diagnostics?.qualifiedSteps += 1
            if let peakSpeed = diagnostics?.peakFilteredSpeed {
                diagnostics?.peakFilteredSpeed = max(peakSpeed, filteredSpeed)
            }
            classifyMotion(at: time, diagnostics: &diagnostics)
        }

        private mutating func clearVelocity() {
            lastMotion = nil
            continuousTravel = 0
            filteredSpeed = 0
            slowSince = nil
            quickSince = nil
        }

        private mutating func classifyMotion(at time: Double, diagnostics: inout StrokeDiagnostics?) {
            let isQuick = gesture == .quickStroke
            if filteredSpeed >= (isQuick ? PettingSession.quickExitSpeed : PettingSession.quickEnterSpeed) {
                slowSince = nil
                if quickSince == nil {
                    quickSince = time
                    if !isQuick { diagnostics?.quickCandidates += 1 }
                }
                let duration = time - (quickSince ?? time)
                if !isQuick, let longestCandidate = diagnostics?.longestQuickCandidate {
                    diagnostics?.longestQuickCandidate = max(longestCandidate, duration)
                }
                if duration >= PettingSession.quickEnterTime {
                    if !isQuick { diagnostics?.quickEntries += 1 }
                    gesture = .quickStroke
                } else if !isQuick {
                    gesture = .slowStroke
                }
            } else {
                quickSince = nil
                if slowSince == nil { slowSince = time }
                if !isQuick || time - (slowSince ?? time) >= PettingSession.quickExitTime {
                    gesture = .slowStroke
                }
            }
        }
    }

    private struct ActiveContact {
        let identity: Int
        var permitsStationaryGestures: Bool
        var resolvedFeedback = false
        var segment: Segment?
    }

    private enum Transition {
        case release(from: PetPose, beganAt: Double, duration: Double)
        case tap(from: PetPose, beganAt: Double, direction: Double)

        var gesture: PettingGesture {
            switch self {
            case .release: .releasing
            case .tap: .tap
            }
        }

        func pose(at now: Double) -> PetPose? {
            switch self {
            case .release(let from, let beganAt, let duration):
                let progress = (now - beganAt) / duration
                guard progress < 1 else { return nil }
                return from.interpolated(to: .rest, fraction: PettingSession.ease(progress))
            case .tap(let from, let beganAt, let direction):
                let progress = (now - beganAt) / 0.27
                guard progress < 1 else { return nil }
                let compressed = PetPose(
                    lean: -direction * 0.14, gaze: direction * 0.58,
                    eyelidClosure: 0.69, bellyCompression: 0.20, attention: 0.42)
                let rebound = PetPose(
                    gaze: direction * 0.23, finDeflection: -0.12, bellyCompression: 0.02, attention: 0.28, cheekPuff: 0.70)
                if progress < 0.24 {
                    return from.interpolated(to: compressed, fraction: PettingSession.ease(progress / 0.24))
                }
                if progress < 0.58 {
                    return compressed.interpolated(
                        to: rebound, fraction: PettingSession.ease((progress - 0.24) / 0.34))
                }
                return rebound.interpolated(
                    to: .rest, fraction: PettingSession.ease((progress - 0.58) / 0.42))
            }
        }
    }

    public private(set) var generation: UInt64?
    package private(set) var strokeDiagnostics: StrokeDiagnostics?
    private var nextGeneration: UInt64 = 0
    private var lastSnapshot: TouchSnapshot?
    private var lastFrameTime: Double?
    private var lastFeedbackTime: Double?
    private var activeContact: ActiveContact?
    private var awaitingRelease = false
    private var transition: Transition?
    private var pose = PetPose.rest

    public init() {}

    public var hasActiveContact: Bool { activeContact?.segment != nil }

    public mutating func continueFromVisiblePose(_ visiblePose: PetPose) {
        guard hasActiveContact else { return }
        pose = visiblePose
    }

    public mutating func start() -> UInt64 {
        start(collectingStrokeDiagnostics: false)
    }

    package mutating func start(collectingStrokeDiagnostics: Bool) -> UInt64 {
        if let generation { return generation }
        strokeDiagnostics = collectingStrokeDiagnostics ? StrokeDiagnostics() : nil
        nextGeneration &+= 1
        generation = nextGeneration
        return nextGeneration
    }

    public mutating func stop() {
        recover(at: lastFrameTime ?? lastSnapshot?.uptime ?? 0)
        generation = nil
        lastSnapshot = nil
        activeContact = nil
        awaitingRelease = false
    }

    /// Revoke the current physical finger, without revoking its input consumer. Outside
    /// samples arm the watchdog too, even though hasActiveContact specifically means a
    /// visible belly segment. A mouse takeover can occur at the exact sample timestamp.
    package mutating func quarantineCurrentContact(at time: Double) {
        guard generation != nil, let last = lastSnapshot, last.contact != nil else { return }
        let t = max(time, last.uptime)
        recover(at: t)
        lastSnapshot = TouchSnapshot(uptime: t, end: .cancelled)
        activeContact = nil
        awaitingRelease = true
    }

    public mutating func resetVisualState() {
        transition = nil
        pose = .rest
        lastFrameTime = nil
    }

    @discardableResult
    public mutating func receive(
        _ snapshot: TouchSnapshot, in generation: UInt64, isWithinPettingRegion: Bool = true,
        hitHorizontal: Double = 0
    ) -> Bool {
        guard generation == self.generation, snapshot.uptime.isFinite, snapshot.uptime >= 0,
            snapshot.uptime > (lastSnapshot?.uptime ?? -.infinity)
        else { return false }

        let previous = lastSnapshot
        lastSnapshot = snapshot
        if let contact = snapshot.contact, !awaitingRelease {
            receive(contact, at: snapshot.uptime, after: previous, inside: isWithinPettingRegion)
        } else if let end = snapshot.end {
            finishContact(
                at: snapshot.uptime, allowsTap: snapshot.allowsTap && isWithinPettingRegion,
                releasePosition: snapshot.releasePosition, hitHorizontal: hitHorizontal)
            activeContact = nil
            awaitingRelease = end == .cancelled
        }
        return true
    }

    public mutating func frame(
        at now: Double, monitoringContactTimeout: Bool = true, isWithinPettingRegion: Bool = true,
        allowsContactFeedback: Bool = true, preservesConsumerOnContactGap: Bool = false
    ) -> Frame {
        guard now.isFinite, now >= (lastFrameTime ?? 0), now >= (lastSnapshot?.uptime ?? 0) else {
            return output(
                haptic: nil, didLoseContact: false, monitoringContactTimeout: monitoringContactTimeout)
        }

        let elapsed = min(now - (lastFrameTime ?? lastSnapshot?.uptime ?? now), 0.1)
        lastFrameTime = now
        var didLoseContact = false
        if monitoringContactTimeout, let snapshot = lastSnapshot, snapshot.contact != nil,
            now - snapshot.uptime >= Self.contactTimeout
        {
            if preservesConsumerOnContactGap {
                quarantineCurrentContact(at: now)
            } else {
                stop()
            }
            didLoseContact = true
        }
        if !isWithinPettingRegion { leavePettingRegion(at: now) }

        var haptic: PettingHaptic?
        if var segment = activeContact?.segment {
            let contactIsFresh =
                !monitoringContactTimeout
                || now - (lastSnapshot?.uptime ?? -.infinity) <= Self.freshContactAge
            let hasContinuousEvidence =
                !monitoringContactTimeout
                || now - segment.continuousSince >= Self.holdTime
            if activeContact?.permitsStationaryGestures == true,
                segment.gesture == .contact,
                segment.farthestTravel <= Self.stationaryTravel,
                now - segment.beganAt >= Self.holdTime,
                contactIsFresh, hasContinuousEvidence
            {
                segment.gesture = .hold
                activeContact?.segment = segment
                haptic = request(.settled, at: now, allowed: allowsContactFeedback)
            }
            pose = pose.interpolated(
                to: targetPose(for: segment, at: now), fraction: 1 - exp(-elapsed / 0.085))
            if segment.gesture == .slowStroke, contactIsFresh, let since = segment.slowSince,
                let lastMotion = segment.lastMotion, now - since >= Self.relaxTime,
                now - lastMotion <= Self.motionGap
            {
                haptic = request(.relaxed, at: now, allowed: allowsContactFeedback)
            }
        } else if let transition {
            if let pose = transition.pose(at: now) {
                self.pose = pose
            } else {
                pose = .rest
                self.transition = nil
            }
        }

        return output(
            haptic: haptic, didLoseContact: didLoseContact,
            monitoringContactTimeout: monitoringContactTimeout)
    }

    private mutating func receive(
        _ contact: TouchContact, at time: Double, after previous: TouchSnapshot?, inside: Bool
    ) {
        var tracking =
            activeContact ?? ActiveContact(identity: contact.identity, permitsStationaryGestures: inside)
        if tracking.identity != contact.identity {
            recover(at: time)
            tracking = ActiveContact(
                identity: contact.identity, permitsStationaryGestures: false, resolvedFeedback: true)
        }
        if inside {
            strokeDiagnostics?.bellySamples += 1
            if let priorTime = previous?.uptime, tracking.segment != nil {
                tracking.segment?.observe(contact, at: time, after: priorTime, diagnostics: &strokeDiagnostics)
            } else {
                tracking.segment = Segment(at: time, contact: contact)
                transition = nil
            }
        } else {
            if let segment = tracking.segment {
                recordBellyExit(segment)
                recover(at: time)
            }
            tracking.segment = nil
            tracking.permitsStationaryGestures = false
        }
        activeContact = tracking
    }

    private mutating func leavePettingRegion(at time: Double) {
        guard let segment = activeContact?.segment else { return }
        recordBellyExit(segment)
        recover(at: time)
        activeContact?.segment = nil
        activeContact?.permitsStationaryGestures = false
    }

    private mutating func recordBellyExit(_ segment: Segment) {
        strokeDiagnostics?.bellyExits += 1
        if segment.isQuickCandidate { strokeDiagnostics?.bellyExitsDuringCandidate += 1 }
    }

    private func targetPose(for segment: Segment, at time: Double) -> PetPose {
        if segment.gesture == .hold {
            let breath = sin(time * 4)
            return PetPose(
                finDeflection: 0.04 * breath, eyelidClosure: 0.86,
                bellyCompression: 0.37 + 0.025 * breath, attention: 0.22)
        }
        guard segment.gesture != .contact, let lastMotion = segment.lastMotion else {
            return PetPose(eyelidClosure: 0.23, bellyCompression: 0.09, attention: 0.17)
        }
        let vitality = 1 - Self.ease((time - lastMotion - Self.motionGap) / 0.25)
        if segment.gesture == .quickStroke {
            return PetPose(
                lean: segment.direction * 0.72 * vitality,
                gaze: segment.direction * 0.64 * vitality,
                finDeflection: sin(time * 18) * 0.72 * vitality,
                eyelidClosure: 0.04 * vitality,
                bellyCompression: 0.18 * vitality,
                attention: 0.17 + 0.38 * vitality)
        }
        let calm = Self.ease((time - (segment.slowSince ?? time)) / Self.relaxTime)
        return PetPose(
            lean: segment.direction * 0.37 * vitality,
            gaze: segment.direction * 0.32 * vitality,
            finDeflection: sin(time * 4) * 0.15 * vitality,
            eyelidClosure: (0.13 + 0.48 * calm) * vitality,
            bellyCompression: (0.10 + 0.13 * calm) * vitality,
            attention: 0.17 + 0.22 * vitality
        )
    }

    private mutating func finishContact(
        at time: Double, allowsTap: Bool, releasePosition: SIMD2<Double>?, hitHorizontal: Double
    ) {
        guard let tracking = activeContact else { return }
        if let segment = tracking.segment, allowsTap, tracking.permitsStationaryGestures,
            segment.gesture == .contact, segment.farthestTravel <= Self.stationaryTravel,
            Self.tapTime.contains(time - segment.beganAt),
            Self.isStationaryRelease(releasePosition, origin: segment.origin)
        {
            let direction = hitHorizontal.isFinite ? min(max(hitHorizontal, -1), 1) : 0
            transition = .tap(from: pose, beganAt: time, direction: direction)
        } else {
            recover(at: time)
        }
    }

    private static func isStationaryRelease(_ position: SIMD2<Double>?, origin: TouchContact) -> Bool {
        guard let position else { return true }
        return (0...1).contains(position.x) && (0...1).contains(position.y)
            && hypot(position.x - origin.x, position.y - origin.y) <= stationaryTravel
    }

    private mutating func recover(at time: Double) {
        if case .release = transition { return }
        guard pose != .rest else {
            transition = nil
            return
        }
        let duration: Double
        switch activeContact?.segment?.gesture {
        case .slowStroke: duration = 0.60
        case .quickStroke: duration = 0.33
        case .hold: duration = 0.55
        default: duration = 0.26
        }
        transition = .release(from: pose, beganAt: time, duration: duration)
    }

    private mutating func request(_ feedback: PettingHaptic, at time: Double, allowed: Bool)
        -> PettingHaptic?
    {
        guard activeContact?.resolvedFeedback == false else { return nil }
        activeContact?.resolvedFeedback = true
        guard allowed, time - (lastFeedbackTime ?? -.infinity) >= Self.feedbackSpacing else {
            return nil
        }
        lastFeedbackTime = time
        return feedback
    }

    private func output(haptic: PettingHaptic?, didLoseContact: Bool, monitoringContactTimeout: Bool)
        -> Frame
    {
        Frame(
            pose: pose,
            gesture: activeContact?.segment?.gesture ?? transition?.gesture ?? .idle,
            haptic: haptic,
            didLoseContact: didLoseContact,
            needsUpdates: activeContact?.segment != nil || transition != nil
                || (monitoringContactTimeout && lastSnapshot?.contact != nil)
        )
    }

    private static func ease(_ fraction: Double) -> Double {
        let unit = min(max(fraction, 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}
