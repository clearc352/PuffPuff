import Foundation
import PuffPuffInteraction

extension PettingSession.StrokeDiagnostics {
    var summary: String {
        let exits = "\(bellyExits) exits, \(bellyExitsDuringCandidate) during quick candidate"
        let steps = "\(validMotionSteps) valid, \(tooFastSteps) too fast, \(qualifiedSteps) filtered"
        return [
            "Belly: \(bellySamples) samples, \(exits)",
            String(format: "Longest belly contact: %.0f ms", longestBellyContact * 1_000),
            String(format: "Travel: %.3f excursion, %.3f path (normalized)", maxExcursion, maxContinuousTravel),
            "Motion steps: \(steps)",
            String(format: "Peak smoothed speed: %.3f / %.2f normalized units/s", peakFilteredSpeed, Self.enterSpeed),
            String(
                format: "Longest quick candidate: %.0f / %.0f ms",
                longestQuickCandidate * 1_000, Self.enterDuration * 1_000),
            "Quick candidates: \(quickCandidates), classifier entries: \(quickEntries)",
        ].joined(separator: "\n")
    }
}

struct TouchStatistics {
    private struct Distribution {
        private(set) var count = 0
        private var total = 0.0
        private var minimum = Double.infinity
        private var maximum = -Double.infinity

        mutating func add(_ value: Double?) {
            guard let value, value.isFinite else { return }
            count += 1
            total += value
            minimum = min(minimum, value)
            maximum = max(maximum, value)
        }

        var summary: String {
            guard count >= 3 else { return "n=\(count) (insufficient)" }
            return String(format: "n=%d mean=%.3f span=%.3f", count, total / Double(count), maximum - minimum)
        }
    }

    private var previousContact: (contact: TouchContact, uptime: Double)?
    private var intervals = Distribution()
    private var speeds = Distribution()
    private var pressure = Distribution()
    private var majorAxis = Distribution()
    private var minorAxis = Distribution()
    private var frameIntervals = Distribution()
    private var lastFrame: Double?
    private(set) var frames = 0
    private var contactFrames = 0
    private var backgroundContactFrames = 0
    private var releases = 0
    private var tapEligibleReleases = 0
    private var cancellations = 0
    private var lastGesture = PettingGesture.idle
    private var gestureEntries: [PettingGesture: Int] = [:]
    private var relaxedRequests = 0
    private var settledRequests = 0
    private var backgroundRequests = 0

    mutating func add(_ snapshot: TouchSnapshot, appIsActive: Bool) {
        frames += 1
        guard let contact = snapshot.contact else {
            previousContact = nil
            switch snapshot.end {
            case .released:
                releases += 1
                if snapshot.allowsTap { tapEligibleReleases += 1 }
            case .cancelled:
                cancellations += 1
            case nil:
                break
            }
            return
        }
        contactFrames += 1
        if !appIsActive { backgroundContactFrames += 1 }
        if let previousContact, previousContact.contact.identity == contact.identity {
            let elapsed = snapshot.uptime - previousContact.uptime
            intervals.add(elapsed * 1000)
            if elapsed > 0 {
                let displacement = hypot(contact.x - previousContact.contact.x, contact.y - previousContact.contact.y)
                speeds.add(displacement / elapsed)
            }
        }
        previousContact = (contact, snapshot.uptime)
        pressure.add(contact.pressure)
        majorAxis.add(contact.majorAxis)
        minorAxis.add(contact.minorAxis)
    }

    mutating func recordFrame(at uptime: Double, _ frame: PettingSession.Frame) {
        if let lastFrame { frameIntervals.add((uptime - lastFrame) * 1000) }
        lastFrame = frame.needsUpdates ? uptime : nil
        if frame.gesture != lastGesture {
            gestureEntries[frame.gesture, default: 0] += 1
            lastGesture = frame.gesture
        }
    }

    mutating func recordHapticRequest(_ event: PettingHaptic, appIsActive: Bool) {
        switch event {
        case .relaxed: relaxedRequests += 1
        case .settled: settledRequests += 1
        }
        if !appIsActive { backgroundRequests += 1 }
    }

    var summary: String {
        let gestures = [PettingGesture.slowStroke, .quickStroke, .tap, .hold, .releasing]
            .map { "\($0)=\(gestureEntries[$0, default: 0])" }.joined(separator: " ")
        return [
            "frames=\(frames), contactFrames=\(contactFrames), backgroundContactFrames=\(backgroundContactFrames)",
            "releases=\(releases), tapEligibleReleases=\(tapEligibleReleases), cancellations=\(cancellations)",
            "gestures[\(gestures)]",
            "hapticRequests[relaxed=\(relaxedRequests) settled=\(settledRequests) background=\(backgroundRequests)]",
            "inputIntervalMs[\(intervals.summary)]",
            "normalizedSpeedPerSecond[\(speeds.summary)]",
            "uiIntervalMs[\(frameIntervals.summary)]",
            "pressure[\(pressure.summary)]",
            "majorAxis[\(majorAxis.summary)]",
            "minorAxis[\(minorAxis.summary)]",
        ].joined(separator: ", ")
    }
}
