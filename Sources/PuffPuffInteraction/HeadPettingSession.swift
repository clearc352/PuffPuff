import Foundation
import simd

public enum HeadPettingStage: Int, Equatable, Sendable {
    case calm, curious, pleased, delighted
}

public struct HeadPettingMilestone: Equatable, Sendable {
    public let stage: HeadPettingStage
    public let seconds: Double
    public let bouts: Int
}

/// Only aggregate recognition state. No pointer position, touch ID, pressure or history.
public enum HeadRubProgressState: Equatable, Sendable {
    case waitingForContact, needsFreshLift, findingReturnStroke, confirmingBout, qualifiedBout
}

/// Presentation only. Owning a contact, acknowledging motion and earning time
/// are deliberately distinct; none of these phases is a haptic command.
public enum HeadRubFeedbackPhase: Equatable, Sendable {
    case idle, contact, moving, returnSuggested, tooFast, active, paused, edgeGrace, needsFreshLift
}
public struct HeadRubFeedbackSnapshot: Equatable, Sendable {
    public let phase: HeadRubFeedbackPhase
    public let effectiveSeconds: Double
    public let fraction: Double
}

public enum HeadPettingFeedback: Equatable, Sendable {
    case onset, continued
    case stage(HeadPettingStage)
}

/// A single opted-in stream of physical touch samples. Not an event monitor or a mouse gesture recognizer.
public struct HeadPettingSession {
    /// Scoring is deliberately separate from the existing first-stroke haptic detector.
    /// A valid, short back-and-forth is enough; movement is measured in normalized pad coordinates.
    private struct ScorePath {
        var anchor: SIMD2<Double>
        var anchorAt: Double
        var origin: SIMD2<Double>
        var axis: SIMD2<Double>?
        var extreme = 0.0
        var sign = 1.0
        var reverseDepth = 0.0
        var reverseTime = 0.0
        var outwardTime = 0.0        // escrow, never exposed as happiness before a credible return
        var visualAt = -Double.infinity
        var visualBeganAt = -Double.infinity
        var outwardHighWater = 0.0
        var movingSamples = 0
        var turnedAt = -Double.infinity
        var lastFreshDirectionalStep = -Double.infinity
        var lastStepAt: Double
        var hasProvenTurn: Bool { turnedAt.isFinite }

        init(at p: SIMD2<Double>, time t: Double) {
            anchor = p; anchorAt = t; origin = p; lastStepAt = t
        }

        mutating func step(_ p: SIMD2<Double>, at t: Double, gap: Double) -> Double {
            guard gap > 0, gap <= 0.10001 else { self = Self(at:p, time:t); return 0 }
            let dt = t - anchorAt, delta = p - anchor, dist = simd_length(delta)
            guard dt > 0 else { return 0 }
            // Let the finger slow to zero and reverse naturally. Do not turn quiet time
            // into moving time, or let a long pause carry old direction into a new gesture.
            if t - lastStepAt > 0.38 { self = Self(at:p, time:t); return 0 }
            if dist < 0.00022 {
                if dt >= 0.065 { anchor = p; anchorAt = t }
                return 0
            }
            let speed = dist / dt
            if speed < 0.014 {
                anchor = p; anchorAt = t; return 0
            }
            guard dt <= 0.10, speed <= 0.85 else {
                self = Self(at:p, time:t); return 0
            }
            anchor = p; anchorAt = t; lastStepAt = t
            let fromOrigin = p - origin
            let amount = simd_length(fromOrigin)
            // Visual acknowledgement needs less travel than scoring. Only novel
            // displacement counts here, so sensor noise cannot maintain a cue.
            if amount > outwardHighWater + 0.00005 {
                outwardHighWater = amount
                movingSamples += 1
                outwardTime = min(0.18, outwardTime + dt)
                if movingSamples >= 3 && amount >= 0.004 && outwardTime >= 0.045 {
                    if !visualBeganAt.isFinite { visualBeganAt = t }
                    visualAt = t
                }
            }
            guard let axis else {
                if amount >= 0.010 { self.axis = fromOrigin / amount; extreme = amount }
                return 0
            }
            let pos = simd_dot(fromOrigin, axis)
            guard abs(simd_dot(delta, axis)) >= dist * 0.48 else { return 0 }
            let advance = (pos - extreme) * sign
            let fresh = t - turnedAt <= 1.40
            if advance > 0 {
                extreme = pos; reverseDepth = 0; reverseTime = 0
                if visualBeganAt.isFinite { visualAt = t }
                if fresh { lastFreshDirectionalStep = t }
                return fresh ? dt : 0
            }
            let depth = -advance
            guard depth > reverseDepth + 0.00005 else { return 0 }
            reverseDepth = depth
            if visualBeganAt.isFinite { visualAt = t }
            // Only previously untraversed movement in this half-turn can pay.
            // After proof, pay as it happens instead of holding every return
            // hostage until the far side; never pay the same sample again.
            if fresh { lastFreshDirectionalStep = t }
            else { reverseTime = min(0.30, reverseTime + dt) }
            let immediate = fresh ? dt : 0
            guard depth >= 0.009 else { return immediate }
            let earned = immediate + reverseTime + (hasProvenTurn ? 0 : outwardTime)
            sign = -sign; extreme = pos; reverseDepth = 0; reverseTime = 0
            turnedAt = t; lastFreshDirectionalStep = t
            return earned
        }
    }

    private struct Rub {
        let id: Int
        var seen: Double
        var anchorTime: Double
        var anchor: SIMD2<Double>
        var scoring: ScorePath
        var validTime = 0.0
        var counted = false
        var suspended = false
        var visualSeen = false
        var lastVisual = -Double.infinity
        var velocityAnchor: SIMD2<Double>
        var fastSamples = 0
        var fastAt = -Double.infinity

        // This independent recognizer acknowledges the first short directional stroke. It never awards points.
        var onsetSpent = false
        var stageSpent = false
        private var firstStep: Double?
        private var onsetOrigin = SIMD2<Double>.zero
        private var onsetSteps = 0
        private var onsetDistance = 0.0

        private mutating func clearOnsetPath() {
            firstStep = nil
            onsetSteps = 0
            onsetDistance = 0
        }

        private mutating func detectOnset(from previous: SIMD2<Double>, to point: SIMD2<Double>, at t: Double, responsive: Bool) {
            guard !onsetSpent else { return }
            if let firstStep, t - firstStep > 0.40 { clearOnsetPath() }
            if firstStep == nil {
                firstStep = t
                onsetOrigin = previous
            }
            onsetSteps += 1
            onsetDistance += simd_length(point - previous)
            let net = simd_length(point - onsetOrigin)
            if let firstStep, t - firstStep >= (responsive ? 0.070 : 0.10), onsetSteps >= 3,
                net >= (responsive ? 0.0055 : 0.0105),
                net >= 0.78 * onsetDistance {
                onsetSpent = true
            }
        }

        init(_ contact: TouchContact, at time: Double) {
            id = contact.identity
            seen = time
            anchorTime = time
            anchor = SIMD2(contact.x, contact.y)
            velocityAnchor = anchor
            scoring = ScorePath(at: anchor, time: time)
        }

        mutating func clearPath(at point: SIMD2<Double>, time: Double) {
            anchor = point
            anchorTime = time
            clearOnsetPath()
        }

        mutating func observeOnset(_ point: SIMD2<Double>, at t: Double, sampleGap: Double, responsive: Bool) {
            let dt = t - anchorTime
            let distance = simd_length(point - anchor)
            guard dt > 0 else { return }
            if distance < (responsive ? 0.0017 : 0.003) {
                if dt >= 0.12 { clearPath(at: point, time: t) }
                return
            }
            let speed = distance / dt
            guard dt <= 0.16, ((responsive ? 0.020 : 0.026)...0.85).contains(speed) else {
                clearPath(at: point, time: t)
                return
            }
            if sampleGap <= 0.085 && dt <= 0.10 {
                detectOnset(from: anchor, to: point, at: t, responsive: responsive)
            } else {
                // A single displacement delivered after a stall is not a sustained movement.
                clearOnsetPath()
            }
            anchor = point
            anchorTime = t
        }

        mutating func movement(_ point: SIMD2<Double>, at t: Double, responsive: Bool) -> Double {
            let gap = t - seen
            // One isolated jump is a bad sample, not grounds for a correction cue.
            if gap > 0, gap <= 0.10, simd_length(point - velocityAnchor) / gap > 0.85 {
                fastSamples = min(3, fastSamples + 1)
                if fastSamples == 3 { fastAt = t }
            } else { fastSamples = 0 }
            velocityAnchor = point
            seen = t
            observeOnset(point, at:t, sampleGap:gap, responsive: responsive)
            let earned = scoring.step(point, at:t, gap:gap)
            if scoring.visualAt == t {
                visualSeen = true
                lastVisual = t
            }
            validTime += earned
            return earned
        }
    }

    /// Physical-motion evidence from this consume call, even when feedback is off or the shared gate is busy.
    /// Safe to count by kind. Contains no positions, identity, timestamp or retained contact history.
    public private(set) var lastFeedbackOpportunity: HeadPettingFeedback?
    /// Non-nil only for the latest consume call that returned true (never proof of felt output).
    public private(set) var lastFeedbackEvent: HeadPettingFeedback?
    public private(set) var stage = HeadPettingStage.calm
    public var hasActiveContact: Bool { rub != nil }
    public var isCelebrating: Bool { celebrationBeganAt != nil }
    /// Credits for measured directional movement, never seconds since landing.
    public static let eggQualifyingSeconds: Double = 4.5
    public static let eggCooldownSeconds: Double = 45
    /// Independent of the time gate: the previous reaction must also have faded below pleased.
    public var isEggRearmed: Bool { eggArmed }
    private static let milestones = [
        HeadPettingMilestone(stage: .curious, seconds: 1.1, bouts: 1),
        HeadPettingMilestone(stage: .pleased, seconds: 3.0, bouts: 1),
        HeadPettingMilestone(stage: .delighted, seconds: eggQualifyingSeconds, bouts: 1)
    ]
    public var qualifyingSeconds: Double { min(happiness, Self.eggQualifyingSeconds) }
    public var qualifyingBouts: Int { min(bouts, 2) }
    public var nextMilestone: HeadPettingMilestone? {
        Self.milestones.first { $0.stage.rawValue > stage.rawValue }
    }
    public var progressState: HeadRubProgressState {
        guard let rub else { return blockedUntilLift ? .needsFreshLift : .waitingForContact }
        if rub.counted { return .qualifiedBout }
        return rub.scoring.hasProvenTurn ? .confirmingBout : .findingReturnStroke
    }
    /// First/return hints are not earned time. Show contact once on engagement;
    /// do not turn this snapshot into a per-frame notification or a motor beat.
    public func rubFeedback(at t: Double) -> HeadRubFeedbackSnapshot {
        let phase: HeadRubFeedbackPhase
        if let r = rub, t.isFinite {
            if r.suspended { phase = .edgeGrace }
            else if (0...0.18).contains(t - r.fastAt) && r.fastAt > r.lastVisual { phase = .tooFast }
            else if r.scoring.hasProvenTurn && r.counted && (0...0.33).contains(t - r.scoring.lastFreshDirectionalStep) {
                phase = .active
            } else if (0...0.30).contains(t - r.lastVisual) && r.scoring.visualBeganAt.isFinite {
                let needsReturn = t - r.scoring.turnedAt > 1.40 && t - r.scoring.visualBeganAt >= 0.58
                phase = needsReturn ? .returnSuggested : .moving
            } else { phase = r.visualSeen ? .paused : .contact }
        } else { phase = blockedUntilLift ? .needsFreshLift : .idle }
        return HeadRubFeedbackSnapshot(phase:phase, effectiveSeconds:qualifyingSeconds,
                                       fraction:qualifyingSeconds / Self.eggQualifyingSeconds)
    }
    public func celebrationCooldownRemaining(at t: Double) -> Double {
        t.isFinite ? max(0, eggAllowedAt - t) : 0
    }
    private(set) var happiness = 0.0
    private(set) var bouts = 0

    private var rub: Rub?
    private var blockedUntilLift = false
    private var lastInput = -Double.infinity
    private var lastAged = -Double.infinity
    private var lastMotion = -Double.infinity
    private var lastEarned = -Double.infinity
    private var lastRequest = -Double.infinity
    private var eggAllowedAt = -Double.infinity
    private var eggArmed = true
    public private(set) var celebrationGeneration: UInt64 = 0
    public private(set) var celebrationBeganAt: Double?
    public private(set) var celebrationVariant: HeadEggVariant?
    private let selectEgg: () -> HeadEggVariant
    private var noticeAt = -Double.infinity
    package private(set) var presentation: RewardPresentation
    package mutating func discardPresentation() { presentation.cancel() }
    private var celebrationEntry = PetPose.rest
    private var celebrationToward = 0.0

    /// Grace can keep a lease alive during a brief reversal but cannot authorize
    /// a motor request on a stationary sample. Every actual beat needs new evidence.
    public func hasDirectionalStep(inSampleAt t: Double) -> Bool {
        guard let rub, rub.counted else { return false }
        return rub.scoring.lastFreshDirectionalStep == t
    }
    public func hasFreshRubMotion(at t: Double) -> Bool {
        guard let rub, rub.counted else { return false }
        return (0...0.10).contains(t - rub.scoring.lastFreshDirectionalStep)
    }
    private var toward = 0.0
    private var lastDraw = -Double.infinity
    private var drawn = PetPose.rest

    private let continuousFeedback: Bool
    private let crescendo: Bool
    // Accents belong to qualified movement, not to an audio-style timer. This clock
    // advances even for muted opportunities, so enabling cannot replay an old beat.
    private var lastOrdinaryAccent = -Double.infinity
    private var lastExpressionAccent = -Double.infinity
    public init(continuousFeedback: Bool = false, crescendo: Bool = false,
                revealOnLift: Bool = false, selectEgg: @escaping () -> HeadEggVariant = HeadEggVariant.draw) {
        presentation = RewardPresentation(waitsForLift: revealOnLift)
        self.selectEgg = selectEgg
        self.continuousFeedback = continuousFeedback || crescendo
        self.crescendo = crescendo
    }
    public var targetRubInterval: Double {
        if stage == .delighted { return 0.90 } // soft landing after the one-shot peak
        return 1.12 - 0.68 * Self.smooth(qualifyingSeconds / (Self.eggQualifyingSeconds - 0.65))
    }

    /// Call only with the active single-finger physical source, including its end and cancel records.
    /// A missing head hit (including button-down or an ineligible region) blocks the whole touch until lift.
    /// The result is ONE expiring request, not proof the device produced feedback.
    @discardableResult
    public mutating func consume(
        _ snapshot: TouchSnapshot, headHit: Double?, allowsFeedback: Bool, pauseAtEdge: Bool = false,
        verifiedLift: Bool = false
    ) -> Bool {
        lastFeedbackOpportunity = nil
        lastFeedbackEvent = nil
        let t = snapshot.uptime
        guard t.isFinite, t > lastInput else { return false }
        lastInput = t
        // Display and input callbacks share uptime, but delivery of a sample can lag a frame slightly.
        if t < lastAged - 0.20 {
            if snapshot.contact != nil { disqualify() }
            return false
        }
        age(at: t)
        guard let c = snapshot.contact else {
            noticeAt = -.infinity
            lastExpressionAccent = -.infinity
            // The transition expires on loss of THIS contact, not on the movie's duration.
            // age(at:) has already revoked stale input. The owner independently checks the
            // fresh, uncovered forehead and physical release at the terminal sample.
            if presentation.lift(at: t, verified: verifiedLift && snapshot.end == .released
                                 && rub != nil && celebrationVariant != nil, lifetime: .infinity) {
                celebrationEntry = drawn
            }
            rub = nil
            if snapshot.end == .cancelled {
                disqualify()
            } else {
                blockedUntilLift = false
            }
            return false
        }
        guard !blockedUntilLift else { return false }
        if pauseAtEdge || rub?.suspended == true {
            guard var current=rub, current.id==c.identity, t-current.seen <= 0.20 else {disqualify();return false}
            if !pauseAtEdge && headHit==nil {disqualify();return false}
            // Break BOTH motion integrators at disengagement AND re-entry. No parked
            // time, outside delta, onset, beat, new bout or celebration can be banked.
            let point=SIMD2(c.x,c.y)
            current.seen=t;current.clearPath(at:point,time:t)
            current.scoring=ScorePath(at:point,time:t)
            current.velocityAnchor=point; current.fastAt = -.infinity; current.fastSamples=0
            current.suspended=pauseAtEdge
            rub=current
            return false
        }
        guard let hit = headHit, hit.isFinite, (-1.0...1.0).contains(hit) else {
            disqualify()
            return false
        }
        guard var current = rub else {
            presentation.cancel()
            celebrationBeganAt = nil
            rub = Rub(c, at: t)
            toward = hit
            return false
        }
        guard current.id == c.identity, t - current.seen <= 0.20 else {
            disqualify()
            return false
        }
        let hadOnset = current.onsetSpent
        let movement = current.movement(SIMD2(c.x, c.y), at: t, responsive: continuousFeedback)
        if !hadOnset && current.onsetSpent { noticeAt = t }
        var opportunity: HeadPettingFeedback? = !hadOnset && current.onsetSpent ? .onset : nil
        if movement > 0 {
            toward += (hit - toward) * (1 - exp(-movement / 0.12))
            if !current.counted && current.validTime >= 0.24 {
                current.counted = true
                bouts = min(3, bouts + 1)
                happiness = min(6.5, happiness + current.validTime)
            } else if current.counted {
                happiness = min(6.5, happiness + movement)
            }
            if current.counted {
                lastMotion = t
                lastEarned = t
                let before = stage
                updateStage(at: t, canCelebrate: true)
                if stage.rawValue > before.rawValue, stage.rawValue >= HeadPettingStage.pleased.rawValue,
                    !current.stageSpent {
                    // Only one later, distinct milestone per contact; don't buzz for every reversal/frame.
                    current.stageSpent = true
                    if opportunity == nil { opportunity = .stage(stage) }
                }
            }
        }
        if crescendo {
            // Do not insert an unrelated 'stage' click between the rhythmic beats.
            if case .stage = opportunity { opportunity = nil }
            // The reversal integrator may release banked time in a single sample. Count
            // it when predicting proximity to the apex; don't cut off the last full second.
            let potential = happiness + current.scoring.reverseTime + (current.counted ? 0 : current.validTime)
            let reserveApex = eggArmed && t >= eggAllowedAt - 0.30 && potential >= Self.eggQualifyingSeconds - 0.30
            if reserveApex || isCelebrating || t - lastOrdinaryAccent < 0.42 {
                opportunity = nil
            } else if opportunity == nil, current.counted, current.scoring.lastFreshDirectionalStep == t,
                      t - lastOrdinaryAccent >= targetRubInterval {
                opportunity = .continued
            }
            if opportunity != nil { lastOrdinaryAccent = t; lastExpressionAccent = t }
        } else if continuousFeedback {
            // Leave the shared 700 ms gate free for the unchanged celebration. A reversal may
            // credit up to 300 ms at once, so reserve a little more than the gate itself.
            let nearingEgg = eggArmed && t >= eggAllowedAt - 1.12 && happiness >= Self.eggQualifyingSeconds - 1.12
            if nearingEgg || isCelebrating {
                opportunity = nil
            } else if opportunity == nil, current.counted, movement > 0,
                      t - lastRequest >= 0.85 {
                // No timer, deferred request or stationary buzz: only a newly earned movement sample.
                opportunity = .continued
            }
        }
        rub = current
        // Consume opportunities even if muted or globally gated by a recent head/belly request.
        // Enabling feedback, later movement and elapsed cooldown cannot replay this sample.
        lastFeedbackOpportunity = opportunity
        guard let opportunity, allowsFeedback, t - lastRequest >= (crescendo ? 0.42 : 0.70) else { return false }
        lastFeedbackEvent = opportunity
        lastRequest = t
        return true
    }

    /// A drag, lost hit or other owner takes over. A currently-held finger may not re-enter without lifting.
    public mutating func cancel(at t: Double) {
        guard t.isFinite, t >= lastInput else { return }
        lastFeedbackOpportunity = nil
        lastFeedbackEvent = nil
        age(at: t)
        if rub != nil { blockedUntilLift = true }
        lastExpressionAccent = -.infinity
        rub = nil
        celebrationBeganAt = nil
        presentation.cancel()
        lastMotion = -.infinity
        lastInput = t
    }

    /// Stop/hide/sleep starts a new input session, not a way to bypass either cooldown.
    public mutating func reset(at t: Double) {
        guard t.isFinite, t >= lastInput else { return }
        let oldRequest = lastRequest, oldAccent = lastOrdinaryAccent
        let oldEggGate = eggAllowedAt
        let oldGeneration = celebrationGeneration
        self = Self(continuousFeedback: continuousFeedback, crescendo: crescendo,
                    revealOnLift: presentation.waitsForLift, selectEgg: selectEgg)
        lastOrdinaryAccent = oldAccent
        lastInput = t
        lastAged = t
        lastRequest = oldRequest
        eggAllowedAt = oldEggGate
        celebrationGeneration = oldGeneration
    }

    /// Pure visual overlay (no positional offset and no haptic output). Add only to the displayed body pose.
    public mutating func advance(at t: Double) -> PetPose {
        guard t.isFinite, t >= lastDraw else { return drawn }
        age(at: t)
        let dt = t - lastDraw
        lastDraw = t
        let warmth = 1 - Self.smooth((t - lastMotion - 0.13) / 0.70)
        let soft = stage.rawValue >= HeadPettingStage.pleased.rawValue
        let curious = stage != .calm
        let accentAge = t - lastExpressionAccent
        let onsetWarmth = hasActiveContact && accentAge >= 0
            ? 0.13 * (1 - Self.smooth(accentAge / 0.25)) : 0
        var target = crescendo ? HeadPettingExpression.pose(seconds: qualifyingSeconds, stage: stage,
            toward: toward, warmth: max(warmth, onsetWarmth), time: t, accentAge: accentAge) : PetPose(
            lean: (curious ? 0.48 : 0.16) * toward * warmth,
            gaze: (curious ? 0.77 : 0.29) * toward * warmth,
            finDeflection: soft ? 0.33 * warmth * sin(t * 5.4) : 0,
            eyelidClosure: (soft ? 0.45 : 0.08) * warmth, attention: 0.38 * warmth)
        if crescendo, hasActiveContact, qualifyingSeconds < 3 {
            target = HeadPettingExpression.noticing(base: target, age: t-noticeAt, toward: toward, seconds: qualifyingSeconds)
        }
        if let began = presentation.beganAt, t - began < HeadRhythmTimeline.duration, let celebrationVariant {
            drawn = celebrationVariant.presented(at: t - began, toward: celebrationToward,
                                                  from: celebrationEntry, settlingTo: target)
            return drawn
        }
        let follow = dt.isFinite ? 1 - exp(-dt / 0.075) : 1
        drawn = drawn.interpolated(to: target, fraction: follow)
        if target == .rest, abs(drawn.lean) + abs(drawn.gaze) + abs(drawn.finDeflection)
            + drawn.eyelidClosure + drawn.attention + drawn.cheekPuff < 0.0001 { drawn = .rest }
        return drawn
    }

    private mutating func disqualify() {
        blockedUntilLift = true
        lastExpressionAccent = -.infinity
        rub = nil
        celebrationBeganAt = nil
        presentation.cancel()
        // earned score still ages on the normal clock; only the visual response stops early.
    }

    private mutating func age(at t: Double) {
        guard t >= lastAged else { return }
        if let r = rub, t - r.seen > 0.20 { disqualify() }
        if let start = celebrationBeganAt, t - start >= HeadRhythmTimeline.duration { celebrationBeganAt = nil }
        if lastEarned.isFinite && lastAged.isFinite {
            let quiet = max(0, t - max(lastAged, lastEarned + 8))
            if quiet > 0 { happiness = max(0, happiness - quiet * (6.5 / 37.0)) }
        }
        lastAged = t
        if happiness == 0 && bouts != 0 {
            // A resting finger can stay on the crown for the entire cooldown. When the
            // old score fades completely, this same contact can prove a new motion
            // phrase from scratch; no artificial lift and no previously banked time.
            bouts = 0
            rub?.counted = false
            rub?.validTime = 0
            rub?.stageSpent = false
        }
        updateStage(at: t, canCelebrate: false)
    }

    private mutating func updateStage(at t: Double, canCelebrate: Bool) {
        let old = stage
        stage = Self.milestones.last(where: { happiness >= $0.seconds && bouts >= $0.bouts })?.stage ?? .calm
        if stage.rawValue < HeadPettingStage.pleased.rawValue { eggArmed = true }
        if stage == .delighted && old != .delighted {
            // A long parked finger can outlast both the mood and the cooldown, then
            // resume rubbing. Never overwrite the still-pending show or bank a second one.
            if canCelebrate && !presentation.pending && eggArmed && t >= eggAllowedAt {
                celebrationVariant = selectEgg()
                celebrationEntry = drawn
                celebrationToward = toward
                celebrationGeneration &+= 1
                celebrationBeganAt = t
                presentation.earn(at: t)
                eggAllowedAt = t + Self.eggCooldownSeconds
            }
            eggArmed = false
        }
    }

    private static func smooth(_ v: Double) -> Double {
        let u = max(0, min(1, v))
        return u * u * (3 - 2 * u)
    }

}
