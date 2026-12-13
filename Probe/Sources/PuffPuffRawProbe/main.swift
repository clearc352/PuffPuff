import Foundation
import OSLog
import OpenMultitouchSupport
import PuffPuffApp
import PuffPuffInteraction

@MainActor
final class OpenMultitouchInput: RawTouchInput {
    private enum ContactSequence {
        private static let maximumEvidenceGap = 0.12

        case idle
        case tracking(id: Int32, lastSampleAt: Double, hasConsecutiveSamples: Bool)
        case waitingForEmpty

        mutating func receive(_ batch: [OMSTouchData], at uptime: Double) -> TouchSnapshot? {
            if batch.isEmpty { return release(at: uptime) }
            if case .waitingForEmpty = self { return nil }
            guard batch.count == 1, let touch = batch.first else { return cancel(at: uptime) }

            switch touch.state {
            case .touching:
                var hasConsecutiveSamples = false
                if case .tracking(let id, let lastSampleAt, _) = self {
                    guard id == touch.id else { return cancel(at: uptime) }
                    hasConsecutiveSamples = Self.isRecent(lastSampleAt, at: uptime)
                }
                guard
                    let contact = TouchContact(
                        identity: Int(touch.id),
                        x: Double(touch.position.x),
                        y: Double(touch.position.y),
                        pressure: Double(touch.pressure),
                        majorAxis: Double(touch.axis.major),
                        minorAxis: Double(touch.axis.minor)
                    )
                else { return cancel(at: uptime) }
                self = .tracking(id: touch.id, lastSampleAt: uptime, hasConsecutiveSamples: hasConsecutiveSamples)
                return TouchSnapshot(uptime: uptime, contact: contact)
            case .notTouching, .breaking, .lingering, .leaving:
                // The terminal ID must agree with the previously observed finger.
                guard case .tracking(let id, _, _) = self else { return nil }
                guard id == touch.id else { return cancel(at: uptime) }
                let position = SIMD2(Double(touch.position.x), Double(touch.position.y))
                return release(at: uptime, position: position)
            case .starting, .hovering, .making:
                if case .tracking = self { return cancel(at: uptime) }
                return nil
            @unknown default:
                return cancel(at: uptime)
            }
        }

        private mutating func release(at uptime: Double, position: SIMD2<Double>? = nil) -> TouchSnapshot? {
            let allowsTap: Bool
            switch self {
            case .idle:
                return nil
            case .tracking(_, let lastSampleAt, let hasConsecutiveSamples):
                allowsTap = hasConsecutiveSamples && Self.isRecent(lastSampleAt, at: uptime)
            case .waitingForEmpty:
                allowsTap = false
            }
            self = .idle
            return TouchSnapshot(uptime: uptime, end: .released, allowsTap: allowsTap, releasePosition: position)
        }

        private mutating func cancel(at uptime: Double) -> TouchSnapshot {
            self = .waitingForEmpty
            return TouchSnapshot(uptime: uptime, end: .cancelled)
        }

        private static func isRecent(_ previous: Double, at uptime: Double) -> Bool {
            uptime > previous && uptime - previous <= maximumEvidenceGap
        }
    }

    private let log = Logger(subsystem: "local.puffpuff", category: "Petting")
    private var batches = 0, singles = 0, touching = 0, multiple = 0, empty = 0, emitted = 0
    private var suppressedSingles = 0, suppressedTerminals = 0
    private var waitingForClear = false
    var deliveryCounts: RawTouchDeliveryCounts? {
        .init(registered:manager?.isListening == true, batches:batches, singles:touching,
              multi:multiple, empty:empty, emitted:emitted, waiting:waitingForClear,
              blocked:suppressedSingles, terminal:suppressedTerminals)
    }
    private var listener: Task<Void, Never>?
    private var manager: OMSManager?
    private var hasOpenedStream = false

    func start(
        receiving: @escaping (TouchSnapshot) -> Void,
        ended: @escaping () -> Void
    ) -> Bool {
        guard listener == nil else { return false }
        let manager = OMSManager.shared
        // 4.0.0 can report success with a nil native listener while a device is
        // coming online. Don't consume the launch attempt as a working session.
        guard manager.startListening(), manager.isListening else { return false }
        self.manager = manager
        let mayHaveBufferedInput = hasOpenedStream
        hasOpenedStream = true
        batches=0; singles=0; touching=0; multiple=0; empty=0; emitted=0
        suppressedSingles=0; suppressedTerminals=0; waitingForClear=false

        listener = Task {
            guard !Task.isCancelled else { return }
            // A fresh process has no earlier session. Its very first .touching
            // can be the whole contact; only a reopened shared stream may be stale.
            var isFirstBatch = mayHaveBufferedInput
            var sequence = ContactSequence.idle
            for await batch in manager.touchDataStream {
                guard !Task.isCancelled else { return }
                batches += 1
                if batch.isEmpty { empty += 1 }
                else if batch.count == 1 {
                    singles += 1
                    if batch.first?.state == .touching { touching += 1 }
                } else { multiple += 1 }
                if isFirstBatch {
                    isFirstBatch = false
                    continue
                }
                // Observe the state before the existing admission gate, never the contact contents.
                if waitingForClear, batch.count == 1, let phase = batch.first?.state {
                    switch phase {
                    case .touching: suppressedSingles += 1
                    case .notTouching, .breaking, .lingering, .leaving: suppressedTerminals += 1
                    default: break
                    }
                }
                let current = sequence.receive(batch, at: ProcessInfo.processInfo.systemUptime)
                if case .waitingForEmpty = sequence { waitingForClear=true } else { waitingForClear=false }
                if let snapshot = current {
                    emitted += 1
                    receiving(snapshot)
                }
            }
            guard !Task.isCancelled else { return }
            ended()
        }
        return true
    }

    func stop() {
        listener?.cancel()
        listener = nil
        if let manager {
            log.notice("Trackpad source summary: batches=\(self.batches) single=\(self.singles) touching=\(self.touching) multi=\(self.multiple) empty=\(self.empty) snapshots=\(self.emitted)")
            _ = manager.stopListening()
            self.manager = nil
        }
    }
}

launchPuffPuff(rawInput: OpenMultitouchInput())
