/// Only the large visual has a second start time. Neither clock can award a
/// gesture, rearm a cooldown, request a haptic or identify a physical finger.
package struct RewardPresentation {
    private enum State {
        case idle
        case held(earnedAt: Double)
        case showing(since: Double)
    }
    let waitsForLift: Bool
    private var state = State.idle

    init(waitsForLift: Bool) { self.waitsForLift = waitsForLift }

    package var pending: Bool {
        if case .held = state { return true }
        return false
    }

    package var beganAt: Double? {
        if case let .showing(time) = state { return time }
        return nil
    }

    mutating func earn(at time: Double) {
        state = waitsForLift ? .held(earnedAt: time) : .showing(since: time)
    }

    /// A repeated terminal, a fresh gesture or late delivery cannot replay an old reward.
    @discardableResult
    mutating func lift(at time: Double, verified: Bool, lifetime: Double) -> Bool {
        guard case let .held(earned) = state else { return false }
        guard verified, time.isFinite, time >= earned, time - earned < lifetime else {
            cancel()
            return false
        }
        state = .showing(since: time)
        return true
    }

    mutating func cancel() { state = .idle }
}
