import AppKit
import PuffPuffInteraction

/// This counts AppKit requests, not pulses: the performer has no physical-delivery acknowledgement.
@MainActor
struct TrackpadFeedback {
    enum Source: String, CaseIterable {
        case stroke = "stroke start", continued = "stroke repeat", stage = "mood change", belly, test
        case syncHead = "head accent", syncFin = "fin accent", syncSettle = "settle accent"
        var pattern: NSHapticFeedbackManager.FeedbackPattern {
            switch self {
            case .stroke, .continued, .test, .syncHead, .syncFin, .syncSettle: .alignment
            case .stage: .levelChange
            case .belly: .generic
            }
        }
    }

    static let preferenceKey = "PuffPuffTrackpadFeedbackEnabled"
    private(set) var enabled: Bool
    private(set) var egg:EggBeatLease?
    private(set) var eggRequests:[Int]=[]
    private(set) var eggResult="尚未触发彩蛋"
    private(set) var seenEggs=0
    private let crescendo: Bool
    private var lastSource: Source?
    private var lastTime = -Double.infinity
    private(set) var counts: [Source: Int] = [:]
    private(set) var foreground = 0
    private(set) var background = 0
    private(set) var last: String?
    private let performer: @MainActor (NSHapticFeedbackManager.FeedbackPattern) -> Void

    static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    init(enabled: Bool, crescendo: Bool = false, performer: @escaping @MainActor (NSHapticFeedbackManager.FeedbackPattern) -> Void = Self.perform) {
        self.enabled = enabled
        self.crescendo = crescendo
        self.performer = performer
    }

    mutating func setEnabled(_ on: Bool) { enabled = on; if !on {cancelEgg("触感关闭")} }

    func eligible(at now: Double, sampleTime: Double? = nil) -> Bool {
        eligible(at: now, sampleTime: sampleTime, minimum: 0.70)
    }

    /// The shorter floor applies only to this opt-in trial and only between two
    /// genuine forehead beats. Manual/belly/legacy sources keep the normal shared gate.
    func headEligible(at now: Double, sampleTime: Double, apex: Bool = false) -> Bool {
        let priorHead = lastSource == .stroke || lastSource == .continued
        let floor = crescendo && priorHead ? (apex ? 0.16 : 0.42) : 0.70
        return eligible(at: now, sampleTime: sampleTime, minimum: floor)
    }

    private func eligible(at now: Double, sampleTime: Double?, minimum: Double) -> Bool {
        guard enabled, now.isFinite, now - lastTime >= minimum else { return false }
        if let sampleTime {
            // Reject a late callback, rather than replaying it after the finger could have lifted.
            let age = now - sampleTime
            guard age.isFinite, (-0.001...0.12).contains(age) else { return false }
        }
        return true
    }

    @discardableResult
    mutating func request(_ source: Source, at now: Double, active: Bool, sampleTime: Double? = nil) -> Bool {
        switch source {case .syncHead,.syncFin,.syncSettle:return false; default:break}
        let allowed: Bool
        if let sampleTime, source == .stroke || source == .continued {
            allowed = headEligible(at: now, sampleTime: sampleTime)
        } else { allowed = eligible(at: now, sampleTime: sampleTime) }
        guard allowed, egg == nil || (source != .stroke && source != .continued) else { return false }
        cancelEgg("其他反馈接管")
        emit(source,at:now,active:active)
        return true
    }

    /// The shorter spacing is private to successive samples of a single belly
    /// phrase. Never interrupt a head egg or weaken its normal shared source gate.
    mutating func requestBellyBeat(_ beat:BellyComfortBeats.Beat,at now:Double,active:Bool,sampleTime:Double)->Bool {
        let floor = beat != .onset && lastSource == .belly ? 0.28 : 0.70
        guard egg==nil,(-0.001...0.090).contains(now-sampleTime),
              eligible(at:now,sampleTime:sampleTime,minimum:floor) else {return false}
        emit(.belly,at:now,active:active)
        return true
    }

    mutating func newEgg(_ key:EggBeatLease.Key?,began:Double,now:Double,matched:Bool){
        seenEggs+=1;eggRequests=[];egg=nil
        guard enabled,matched else{eggResult="仅动画";return}
        guard let key,headEligible(at:now,sampleTime:began,apex:true),(-0.001...0.045).contains(now-began) else{eggResult="首拍限流或输入过期，没有补拍";return}
        egg=EggBeatLease(key:key,began:began);eggResult="等待本帧"
    }
    mutating func cancelEgg(_ reason:String){
        guard egg != nil else{return};egg=nil;eggResult="已取消："+reason
    }
    mutating func submitEgg(_ key:EggBeatLease.Key, at now:Double,sample:Double,motion:Bool,active:Bool){
        guard var lease=egg else{return}
        guard enabled,lease.valid(key,at:now,motion:motion),(-0.001...0.045).contains(now-sample) else{cancelEgg("无新鲜同指揉动或节拍过期");return}
        guard lease.issued>0 || headEligible(at:now,sampleTime:sample,apex:true) else{cancelEgg("首拍限流");return}
        guard let i=lease.take(key,at:now,sample:sample,motion:motion) else{return}
        emit([.syncHead,.syncFin,.syncSettle][i-1],at:now,active:active)
        eggRequests.append(Int(((now-lease.began)*1000).rounded()))
        eggResult="已请求 "+String(i)+"/3 拍"
        egg = i < HeadRhythmTimeline.beatOffsets.count ? lease:nil
    }
    private mutating func emit(_ source:Source,at now:Double,active:Bool){
        lastTime = now; lastSource = source
        // Synchronous, on the main actor. In particular, never make the onset wait for a render tick or focus change.
        performer(source.pattern)
        counts[source, default: 0] += 1
        if active { foreground += 1 } else { background += 1 }
        last = "\(source.rawValue) · \(active ? "foreground" : "background")"
    }

    var summary: String {
        let sources = Source.allCases.map { "\($0.rawValue)=\(counts[$0, default: 0])" }.joined(separator: ", ")
        return "Trackpad Feedback: \(enabled ? "On" : "Off")\nRequests: \(sources)\nForeground=\(foreground), background=\(background); last: \(last ?? "none")."
    }
}
