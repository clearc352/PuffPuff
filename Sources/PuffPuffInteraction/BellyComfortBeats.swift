import Foundation

/// A short phrase on verified movement, not a wall-clock timer. All pulses use the
/// same system preset. Onset: one; first turn: a slow pair; established rub: a closer trio.
public struct BellyComfortBeats {
    public enum Beat: Sendable { case onset, slowPair, rollingThree }
    private static let thresholds = [1.00,1.46,2.16,2.50,2.86] // seconds of effective movement
    private var finger:Int?
    private var onsetSeen=false
    private var index=0
    private var lastEarned = -Double.infinity
    private var lastBeat = -Double.infinity
    private var needsAnchor=false
    public init() {}
    public mutating func reset() {self=Self()}
    /// A partial phrase never resumes after a gap. A still-unused later phrase may
    /// start on genuine new movement. Re-entering is itself silent.
    public mutating func pause() {
        if index==1 {index=2}
        if index==3 || index==4 {index=5}
        needsAnchor=true;lastEarned = -.infinity
    }
    /// 'earned' is an increment of the belly gesture's actual qualifying seconds on
    /// *this* input sample, not a "finger present" or visual-release flag.
    public mutating func take(_ s:TouchSnapshot,verified:Bool,onset:Bool,earned:Bool,seconds:Double,turns:Int)->Beat? {
        guard s.end==nil, let c=s.contact else {reset();return nil}
        guard verified && s.uptime.isFinite && seconds.isFinite else {pause();return nil}
        if let finger, finger != c.identity { reset();return nil }
        finger=c.identity
        if needsAnchor {needsAnchor=false;return nil}
        let t=s.uptime
        if onset && !onsetSeen {
            onsetSeen=true;lastBeat=t;lastEarned=t;return .onset
        }
        guard earned else {
            if t-lastEarned>0.20 && lastEarned.isFinite {pause()}
            return nil
        }
        if lastEarned.isFinite && t-lastEarned>0.20 {
            pause();needsAnchor=false;lastEarned=t;return nil
        }
        lastEarned=t
        guard onsetSeen,index<Self.thresholds.count else{return nil}
        let threshold=Self.thresholds[index]
        guard seconds>=threshold else{return nil}
        let i=index;index+=1
        // A fast-forward, missing qualifier, crowded source gate, or missed first
        // note drops rather than stacking/catching up the remainder of that phrase.
        guard seconds-threshold<=0.10,t-lastBeat>=0.28,turns >= (i<2 ? 1:2) else {
            index=i<2 ? 2:5
            return nil
        }
        lastBeat=t
        return i<2 ? .slowPair:.rollingThree
    }
}
