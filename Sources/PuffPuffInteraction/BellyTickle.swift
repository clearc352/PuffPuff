import Foundation
import simd

/// Cosmetic belly response only. No reference to forehead mood, haptics, the mouse or the window.
public struct BellyTickleFrame: Equatable, Sendable {
    public var roll=0.0, lift=0.0, pitch=0.0, left=0.0, right=0.0
    public var lids=0.0, cheeks=0.0, open=0.0, squash=0.0, inflation=0.0
    public var anchor:SIMD3<Float>?, anchorWeight=0.0
    public var isRevealing=false
    /// The last part of the release rides on top of DesktopMotion settling into live idle.
    public var yieldsToIdle=false
    public static let rest=Self()
    public func face(_ p:PetPose)->PetPose {
        if self == .rest {return p}
        return .init(lean:p.lean,gaze:p.gaze,finDeflection:p.finDeflection,
            eyelidClosure:p.eyelidClosure+(1-p.eyelidClosure)*lids,
            bellyCompression:p.bellyCompression,attention:p.attention,breathing:p.breathing,
            cheekPuff:max(p.cheekPuff,cheeks))
    }
    public func body(_ b:ExhaleBodyFrame)->ExhaleBodyFrame {
        if pitch == 0 && lift == 0 && squash == 0 && inflation == 0 {return b}
        var r=b
        r.pitch+=Float(pitch); r.height+=Float(lift)
        let k=Float(squash)
        r.axes *= SIMD3(1+0.39*k, 1-k, 1+0.58*k)
        // Round the belly along all three local axes, most in depth then height.
        // The same transformed model drives rendering and hit-testing (not a camera zoom).
        let air=Float(inflation)
        r.axes *= SIMD3(1+0.15*air,1+0.19*air,1+0.225*air)
        return r
    }
}

public struct BellyTickleSession {
    public static let requiredSeconds=3.2, cooldown=30.0
    // A longer visual finish must not change the existing input or haptic timing.
    public static let feedbackWindow=3.12
    private static let holdEnd=1.86, rewardReturn=1.86, offerReturn=1.14
    public static let duration=holdEnd+rewardReturn
    /// The third water line and its belly-up response have one qualification, independent of the bubble toggle.
    public static func comfortStage(seconds:Double,turns:Int)->Int {
        if seconds>=1.25 && turns>=1 {return 3}
        return seconds>=0.55 ? 2:1
    }
    public private(set) var seconds=0.0, turns=0
    public private(set) var awardTime: Double?
    private var id:Int?, axis:SIMD2<Double>?, sign=1.0, side=1.0
    private var startPoint=SIMD2<Double>.zero, last=SIMD2<Double>.zero
    private var lastTime=0.0, lastSample = -Double.infinity, lastMotion = -Double.infinity
    private var extreme=0.0, locked=false
    package private(set) var presentation: RewardPresentation
    private var showAt: Double? { presentation.beganAt }
    private var bloomAt:Double?, returnAt:Double?
    private struct Handoff {
        let pose: BellyTickleFrame
        let acquired: Double
        var released: Double?
    }
    private var handoff: Handoff?
    package var hasHandoff: Bool { handoff != nil }
    private var bloomSide=1.0, bloomWarm=0.0, bloomAnchor:SIMD3<Float>?
    public init(revealOnLift: Bool = false) {
        presentation = RewardPresentation(waitsForLift: revealOnLift)
    }
    public func cooling(at t:Double)->Bool {awardTime.map{t-$0<Self.cooldown} ?? false}
    private mutating func clearContact(){
        id=nil;axis=nil;seconds=0;turns=0;lastMotion = -.infinity;lastSample = -.infinity
    }
    /// Hard ownership/lifecycle changes immediately clear the show, but never reset its cooldown.
    public mutating func interrupt() {
        clearContact(); locked = false; presentation.cancel()
        bloomAt = nil; returnAt = nil; handoff = nil
    }
    /// A fresh, verified touch owns the gesture immediately. Retire the show but
    /// preserve the last *published* silhouette, not a later sample or a new award.
    package mutating func takeOver(_ published: BellyTickleFrame, at t: Double) {
        // A hard loss can arrive between draws. Never resurrect its stale frame.
        let resumable = bloomAt != nil || hasHandoff
        interrupt()
        guard resumable, t.isFinite, published.anchor != nil || published.isRevealing else { return }
        var pose = published
        pose.isRevealing = false
        handoff = Handoff(pose: pose, acquired: t)
    }

    /// Keep the new hit under the finger. Let facial accents go immediately, but
    /// wait for the new owner to release before unwinding the inherited transform.
    /// No old beat, reveal, scoring contact or queued motion survives this bridge.
    package mutating func displayedFrame(at t: Double, protectingContact: Bool) -> BellyTickleFrame {
        let live = frame(at: t)
        guard var bridge = handoff, t.isFinite else { return live }
        if !protectingContact && bridge.released == nil {
            bridge.released = t
            handoff = bridge
        }
        var v = bridge.pose
        // A full tip needs more time than the last few degrees of a landing.
        // Bound this below the first possible new offer (1.25 s).
        let span = min(Self.offerReturn, 0.32 + 0.76 * abs(v.roll) + 0.22 * v.inflation)
        let progress = bridge.released.map { max(0, (t - $0) / span) } ?? 0
        guard progress < 1, live.anchor == nil, !live.isRevealing else {
            handoff = nil
            return live
        }
        let body = 1 - ramp(progress, 0, 1)
        let face = 1 - ramp(t - bridge.acquired, 0, 0.28)
        v.roll *= body; v.lift *= body; v.pitch *= body
        v.inflation *= body; v.squash *= body; v.anchorWeight *= body
        v.left *= face; v.right *= face
        v.lids = max(live.lids, v.lids * face)
        v.cheeks = max(live.cheeks, v.cheeks * face)
        v.open = max(live.open, v.open * face)
        v.yieldsToIdle = v.yieldsToIdle || progress >= 0.70
        return v
    }

    /// End eligibility immediately but let a previously earned pose come home.
    /// The return clock is independent of id, seconds and turns: neither a fresh
    /// baseline nor repeated stationary samples may erase or restart a landing.
    private mutating func releaseOffer(at t:Double, finishTip:Bool=false) {
        guard let bloomAt,showAt==nil else{return}
        if let scheduled=returnAt {
            if !finishTip {returnAt=min(scheduled,t)}
            return
        }
        let at=min(t,lastMotion+0.85)
        // A very quick intentional lift can finish the initial offer. No second
        // rotation is added when the fingertip stops pinning the mesh.
        returnAt=finishTip ? max(at,bloomAt+1.04) : at
    }
    /// Only the controller can certify a visible, unobstructed patch exit.
    /// Ownership, score and beats still end now. Lifecycle/cover call interrupt().
    public mutating func leaveVisiblePatch(at t:Double) {
        if presentation.pending { presentation.cancel() }
        releaseOffer(at:t)
        clearContact();locked=true
    }
    private mutating func rejectContact() {
        if presentation.pending { presentation.cancel() }
        if showAt==nil && returnAt==nil {bloomAt=nil}
        clearContact();locked=true
    }
    private mutating func start(_ p:SIMD2<Double>,_ t:Double,_ finger:Int) {
        if showAt != nil {
            // Admission here already requires that the full cooldown has elapsed.
            presentation.cancel();bloomAt=nil;returnAt=nil
        } else {releaseOffer(at:t)}
        clearContact();id=finger;startPoint=p;last=p;lastTime=t;lastSample=t;extreme=0;sign=1
    }
    /// A soft seam preserves previously earned motion but the return point is only a
    /// baseline. Neither the missing time nor a turn across the gap can earn progress.
    public mutating func rebase(_ c:TouchContact,at t:Double) {
        guard id==c.identity,t.isFinite,t>=lastSample else{return}
        let p=SIMD2(c.x,c.y);last=p;startPoint=p;axis=nil;sign=1;extreme=0
        lastTime=t;lastSample=t;lastMotion=t
    }
    /// Call only from input delivery, not a render timer. Pad-space deltas make a
    /// moving fish or an unmoving hand incapable of earning the reveal.
    @discardableResult public mutating func consume(_ s:TouchSnapshot,verifiedRaw:Bool,surface:SIMD3<Float>?=nil)->Bool {
        let t=s.uptime
        guard t.isFinite else{return false}
        if let end=s.end {
            if end == .cancelled {interrupt()}
            else {
                if presentation.pending {
                    guard verifiedRaw, id != nil, (0...0.20).contains(t-lastSample) else {
                        interrupt()
                        return false
                    }
                    presentation.lift(at: t, verified: true, lifetime: Self.duration)
                }
                releaseOffer(at:t,finishTip:true);clearContact();locked=false
            }
            return false
        }
        guard let c=s.contact else{return false}
        guard verifiedRaw else {rejectContact();return false}
        if presentation.pending {
            // The third-wave anchor and local responses remain live under this one finger.
            // This branch cannot earn a second score, reversal, cooldown or feedback beat.
            guard id == c.identity, t >= lastSample, t-lastSample <= 0.25 else {
                rejectContact()
                return false
            }
            lastSample = t
            lastMotion = t
            return false
        }
        if presentation.waitsForLift, showAt != nil { interrupt() }
        guard !locked,!cooling(at:t) else{return false}
        let p=SIMD2(c.x,c.y)
        if let old=id, old != c.identity {rejectContact();return false}
        guard id != nil else {start(p,t,c.identity);return false}
        guard t>lastSample else {return false}
        if t-lastSample>0.25 || (lastMotion.isFinite && t-lastMotion>0.85) {
            start(p,t,c.identity);return false
        }
        lastSample=t
        let d=p-last,step=simd_length(d),dt=t-lastTime
        guard step>=0.0016 else{return false}
        last=p;lastTime=t
        guard dt>0,dt<=0.18,step<=0.065,(0.014...1.35).contains(step/dt) else {
            if step>0.065 || (dt>0 && step/dt>1.35) {start(p,t,c.identity)}
            return false
        }
        let net=p-startPoint
        if axis == nil {
            let l=simd_length(net)
            guard l>=0.009 else{return false}
            axis=net/l;extreme=l;lastMotion=t
        }
        guard let axis else{return false}
        let projected=simd_dot(net,axis),motion=simd_dot(d,axis)
        guard abs(motion)>=step*0.35 else{return false}
        if (projected-extreme)*sign>0 {extreme=projected}
        else if (extreme-projected)*sign>=0.012 {
            turns+=1;sign = -sign;extreme=projected
        }
        // Only actual coherent live motion, not a wall-clock hold.
        seconds+=min(0.075,dt);lastMotion=t
        side=(axis.x*sign >= 0 ? 1 : -1)
        if bloomAt==nil || returnAt != nil,Self.comfortStage(seconds:seconds,turns:turns)==3 {
            bloomAt=t;bloomSide=side;bloomAnchor=surface;returnAt=nil;bloomWarm=ramp(seconds,0.32,Self.requiredSeconds)
            // An expired award must not mask the new contact's release envelope.
            presentation.cancel()
        }
        guard seconds>=Self.requiredSeconds,turns>=2 else{return false}
        awardTime = t
        presentation.earn(at: t)
        if !presentation.pending { clearContact() }
        return true
    }
    private func ramp(_ t:Double,_ a:Double,_ b:Double)->Double {
        let x=max(0,min(1,(t-a)/(b-a)));return x*x*(3-2*x)
    }
    private func bell(_ t:Double,_ a:Double,_ b:Double,_ c:Double)->Double {
        ramp(t,a,b)*(1-ramp(t,b,c))
    }
    /// Sample the live pose up to the start of the return, never a canned
    /// fully-inflated pose. The same sample seeds every independent return curve.
    private func offered(at t:Double,from start:Double)->BellyTickleFrame {
        let a=t-start
        let earned=showAt.map{t-$0}
        var v=BellyTickleFrame()
        v.isRevealing=earned != nil
        let tuck=bell(a,0,0.14,0.38)
        let tip=ramp(a,0.08,0.60)
        let air=ramp(a,0.47,1.28)
        let settle=bell(a,1.16,1.37,1.68)
        let swell=earned.map{ramp($0,0.05,0.68)} ?? 0
        let reward=swell*tip
        v.anchor=bloomAnchor
        v.anchorWeight=1-swell
        let wave=(a>1.25 ? sin((a-1.25)*3.25)*ramp(a,1.25,1.65):0)
        let grin=earned.map{bell($0,0.72,1.11,1.41)+0.75*bell($0,1.34,1.62,1.91)} ?? 0
        v.roll=bloomSide*(0.50*tip-0.055*tuck+1.18*reward+0.018*wave)
        v.pitch = -0.36*tip+0.07*tuck+0.08*reward
        v.lift=0.001*tip-0.004*tuck+0.0019*wave-0.009*reward
        v.inflation=air*(0.72+0.30*swell+0.045*settle+0.017*wave)
        v.squash=0.025*tuck+0.015*grin
        let paddle=bell(a,0.12,0.34,0.69)
        let near=0.32*paddle-0.23*tip+0.10*wave+0.27*grin
        let far=0.20*paddle-0.16*tip-0.09*wave+0.17*grin
        v.left=bloomSide>0 ? near:far; v.right=bloomSide>0 ? far:near
        v.lids=min(0.93,0.35*bloomWarm*(1-tip)+0.44*tip+0.17*air+0.17*grin)
        v.cheeks=min(0.95,0.16*bloomWarm*(1-tip)+0.18*tip+0.37*air+0.16*grin)
        v.open=min(0.90,0.12*bloomWarm*(1-tip)+0.20*paddle+0.16*air+0.40*grin)
        return v
    }

    private func returning(_ source:BellyTickleFrame,progress p:Double)->BellyTickleFrame {
        var v=source
        let amplitude=min(1,abs(source.roll)*0.56+source.inflation*0.66)
        // Breathe out first, sweep the fins to right the body, then float just
        // past neutral. A barely-started offer can't manufacture a big flourish.
        let exhale=bell(p,0,0.20,0.52)*amplitude
        let sweep=bell(p,0.08,0.36,0.72)*amplitude
        let float=bell(p,0.46,0.73,1)*amplitude
        let counter=bell(p,0.70,0.855,1)
        v.inflation *= 0.70*(1-ramp(p,0,0.61))+0.30*(1-ramp(p,0.36,0.92))
        v.roll *= 1-ramp(p,0.085,0.835)-0.043*counter
        v.pitch *= 1-ramp(p,0.16,0.93)
        v.lift=source.lift*(1-ramp(p,0.14,0.82))-0.003*exhale+0.006*float
        v.squash *= 1-ramp(p,0,0.52)
        v.anchorWeight *= 1-ramp(p,0,0.72)
        let fins=1-ramp(p,0.14,0.88)
        let near=0.38*sweep-0.12*float, far=0.13*sweep+0.10*float
        v.left=source.left*fins+(bloomSide>0 ? near:far)
        v.right=source.right*fins+(bloomSide>0 ? far:near)
        v.cheeks *= 1-ramp(p,0.10,0.84)
        v.open=source.open*(1-ramp(p,0.12,0.68))+0.145*exhale
        v.lids=min(0.94,source.lids*(1-ramp(p,0.06,0.83))+0.59*amplitude*bell(p,0.34,0.49,0.68))
        v.yieldsToIdle=p>=0.70
        return v
    }

    public func frame(at t:Double)->BellyTickleFrame {
        guard t.isFinite else{return .rest}
        var v=BellyTickleFrame.rest
        if let start=bloomAt,t>=start {
            let landing=showAt.map{$0+Self.holdEnd} ?? returnAt ?? (lastMotion+0.85)
            let span=showAt == nil ? Self.offerReturn : Self.rewardReturn
            if t<landing {return offered(at:t,from:start)}
            if t<landing+span {
                v=returning(offered(at:landing,from:start),progress:(t-landing)/span)
            }
            // Only a genuinely new rub may add its own early expression over
            // a previous return. The tail never grants a turn, beat or score.
            if returnAt==nil {return v}
        }
        guard id != nil,!cooling(at:t) else{return v}
        let k=ramp(seconds,0.32,Self.requiredSeconds)*(1-ramp(t-lastMotion,0.15,0.48))
        v.lids=max(v.lids,0.35*k);v.cheeks=max(v.cheeks,0.16*k);v.open=max(v.open,0.12*k)
        return v
    }
}
