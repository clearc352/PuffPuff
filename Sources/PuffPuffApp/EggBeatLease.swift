import PuffPuffInteraction

/// An expiring capability for the two remaining beats of exactly one real celebration.
struct EggBeatLease {
    struct Key: Equatable { let session:UInt64, egg:UInt64; let finger:Int }
    var key:Key
    let began:Double
    private(set) var issued=0
    private var last = -Double.infinity
    init(key:Key,began:Double){self.key=key;self.began=began}
    var nextOffset:Double {HeadRhythmTimeline.beatOffsets[issued]}
    func valid(_ key:Key,at now:Double, motion:Bool) -> Bool{
        let age=now-began
        return self.key==key && motion && age.isFinite && age >= -0.001 && age<=nextOffset+0.048
    }
    func due(at t:Double)->Bool {
        guard t-began+1e-8>=nextOffset else{return false}
        return issued==0 || t-last+1e-8 >= HeadRhythmTimeline.beatOffsets[issued]-HeadRhythmTimeline.beatOffsets[issued-1]
    }
    /// Guaranteed one request per fresh sample; disallow triggering from the watchdog or replaying a missed accent.
    mutating func take(_ key:Key,at now:Double,sample:Double,motion:Bool)->Int?{
        guard valid(key,at:now,motion:motion),(-0.001...0.045).contains(now-sample),due(at:now) else{return nil}
        last=now;issued+=1;return issued
    }
}
