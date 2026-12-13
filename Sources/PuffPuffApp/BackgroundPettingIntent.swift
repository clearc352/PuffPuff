import Foundation

/// The user's durable choice and a single visible-lifecycle start opportunity are distinct.
struct BackgroundPettingIntent {
    static let key = "PuffPuffBackgroundPettingEnabled"
    private(set) var enabled: Bool
    private var pending: Bool
    private static let launchDelays: [Duration] = [.milliseconds(250), .milliseconds(650), .milliseconds(1500)]
    private var nextRetry = 0
    init(in defaults: UserDefaults) {
        enabled = defaults.object(forKey: Self.key) == nil || defaults.bool(forKey: Self.key)
        pending = enabled
    }
    mutating func choose(_ value: Bool, in defaults: UserDefaults) {
        enabled = value; pending = value
        // An explicit retry is one attempt. Only automatic startup gets a grace period.
        nextRetry = Self.launchDelays.count
        defaults.set(value, forKey: Self.key)
    }
    mutating func armForVisibleCycle() {
        pending = enabled
        nextRetry = 0
    }
    // Only an actual failed registration can call this. Silence from an idle
    // trackpad and a lost contact are never reasons to recycle a live stream.
    mutating func retryFailedRegistration() -> Duration? {
        guard enabled, !pending, nextRetry < Self.launchDelays.count else { return nil }
        pending = true
        defer { nextRetry += 1 }
        return Self.launchDelays[nextRetry]
    }
    mutating func takeStartIfReady(_ ready: Bool) -> Bool {
        guard ready, enabled, pending else { return false }
        pending = false
        return true
    }
}
