import PuffPuffInteraction

@MainActor
public protocol RawTouchInput {
    func start(
        receiving: @escaping (TouchSnapshot) -> Void,
        ended: @escaping () -> Void
    ) -> Bool

    func stop()
    var deliveryCounts: RawTouchDeliveryCounts? { get }
}

public extension RawTouchInput {
    var deliveryCounts: RawTouchDeliveryCounts? { nil }
}

/// Session totals only. The registration flag is not a claim about device activity.
public struct RawTouchDeliveryCounts: Sendable {
    let registered: Bool, waiting: Bool
    let batches: Int, singles: Int, multi: Int, empty: Int, emitted: Int, blocked: Int, terminal: Int
    public init(registered: Bool, batches: Int, singles: Int, multi: Int, empty: Int,
                emitted: Int, waiting: Bool, blocked: Int, terminal: Int) {
        self.registered=registered; self.waiting=waiting
        self.batches=batches; self.singles=singles; self.multi=multi; self.empty=empty
        self.emitted=emitted; self.blocked=blocked; self.terminal=terminal
    }
}

/// Six aggregate checkpoints, never sensor samples, IDs or contact timestamps.
/// An explicit menu request is the only way to display or log this digest.
struct RawTouchDigest {
    struct Metrics {
        let source: RawTouchDeliveryCounts
        let finger, off, obstruction, pass, button, fence, head, belly, cancel, lift: Int
        let upper, native, uncertain: Int
        let mustLift: Bool

        func change(since old: Metrics?, span: String) -> String {
            let a=source, b=old?.source
            func delta(_ value:Int, _ previous:Int?) -> Int { value - (previous ?? 0) }
            return "\(span) batches=\(delta(a.batches,b?.batches)) single=\(delta(a.singles,b?.singles)) multi=\(delta(a.multi,b?.multi)) empty=\(delta(a.empty,b?.empty)) emitted=\(delta(a.emitted,b?.emitted))" +
                " wait=\(a.waiting ? 1:0) held=\(delta(a.blocked,b?.blocked)) heldEnd=\(delta(a.terminal,b?.terminal))" +
                " finger=\(delta(finger,old?.finger)) off=\(delta(off,old?.off)) veto=\(delta(obstruction,old?.obstruction))" +
                " upper=\(delta(upper,old?.upper)) native=\(delta(native,old?.native)) uncertain=\(delta(uncertain,old?.uncertain))" +
                " pass=\(delta(pass,old?.pass)) down=\(delta(button,old?.button)) fence=\(delta(fence,old?.fence)) mustLift=\(mustLift ? 1:0)" +
                " cancel=\(delta(cancel,old?.cancel)) lift=\(delta(lift,old?.lift)) head=\(delta(head,old?.head)) belly=\(delta(belly,old?.belly))"
        }
    }
    private var points: [(at: Double, value: Metrics)] = []
    func due(at time:Double) -> Bool { points.last.map{time - $0.at >= 5} ?? true }
    mutating func record(_ metrics:Metrics, at time:Double) {
        guard due(at:time) else {return}
        if points.count >= 6 {points.removeFirst()}
        points.append((time,metrics))
    }
    func lines(_ current:Metrics, at time:Double) -> [String] {
        var lines=[current.change(since:nil,span:"total registered=\(current.source.registered ? 1:0)")]
        var next = (at:time,value:current)
        for point in points.reversed() {
            guard point.at <= next.at, time-point.at <= 35 else {break}
            let span="\(Int(time-point.at))–\(Int(time-next.at))s ago"
            lines.append(next.value.change(since:point.value,span:span))
            next=point
        }
        return lines
    }
}
