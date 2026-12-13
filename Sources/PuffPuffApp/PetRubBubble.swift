import AppKit
import PuffPuffInteraction

/// The chip presents existing session evidence. No scheduling, scorekeeping or actuators.
struct RubBubbleCue: Equatable {
    enum Kind: Equatable {case meeting, rubbing, paused, turn, slower, edge, reland, cooldown, bellyWaves}
    let kind:Kind
    let ticks:Int
    // Used only in the detailed diagnostic view. The chip does not print these two lines.
    let title:String
    let detail:String
    var label:String? {
        switch kind {
        case .turn: "往回摸"
        case .slower: "慢一点"
        case .edge: "摸回来"
        case .reland: "重新落指"
        default: nil
        }
    }
    // The words remain available to the diagnostic view; no words are drawn in the bubble.
    var guideSymbol:String? {
        switch kind {
        case .turn: "arrow.uturn.backward"
        case .slower: "tortoise"
        case .edge: "arrow.down.left.circle"
        case .reland: "hand.point.up.left"
        case .cooldown: "moon.fill"
        default: nil
        }
    }
    static func belly(_ lines:Int)->Self {.init(kind:.bellyWaves,ticks:min(3,max(1,lines)),title:"肚皮水纹",detail:"有效揉动与折返逐渐加深")}
    static func earnedHeart(_ phase: HeadRubFeedbackPhase) -> Self? {
        switch phase {
        case .idle, .needsFreshLift: return nil
        case .edgeGrace: return Self(kind: .edge, ticks: 36, title: "摸回来", detail: "移回额头即可接续")
        default: return Self(kind: .rubbing, ticks: 36, title: "好舒服", detail: "已完成轻抚")
        }
    }
    static let moon = Self(kind:.cooldown,ticks:0,title:"正在小憩",detail:"彩蛋冷却中")
    var size:CGSize {.init(width:34,height:24)}
    static func cue(_ s:HeadRubFeedbackSnapshot,stage:HeadPettingStage,remaining:Double,
                    variant:HeadEggVariant,celebrating:Bool,armed:Bool)->Self? {
        make(s.phase,fraction:s.fraction,remaining:remaining,celebrating:celebrating,armed:armed)
    }
    static func make(_ phase:HeadRubFeedbackPhase,fraction:Double,remaining:Double,celebrating:Bool,armed:Bool)->Self? {
        guard remaining<=0,!celebrating else{return nil} // Satisfaction, sleep, waking: the fish performs.
        let ticks=Int(floor(min(1,max(0,fraction.isFinite ? fraction : 0))*36))
        func cue(_ kind:Kind,_ title:String,_ detail:String)->Self {Self(kind:kind,ticks:ticks,title:title,detail:detail)}
        switch phase {
        case .idle:return nil
        case .contact,.moving:return cue(.meeting,"摸到我啦","在额头轻轻来回")
        case .active:return !armed && ticks==36 ? nil : cue(.rubbing,"正在轻抚","爱心随有效抚摸填充")
        case .returnSuggested:return cue(.turn,"往回摸","沿刚才的方向返回")
        case .tooFast:return cue(.slower,"慢一点","不用追着摸")
        case .edgeGrace:return cue(.edge,"摸回来","移回额头即可接续")
        case .needsFreshLift:return cue(.reland,"重新落指","在额头重新开始")
        case .paused:return cue(.paused,"停一下","继续来回即可")
        }
    }
    /// Only eyes and fins acknowledge acquiring a real head contact. Do not move the
    /// forehead beneath the cursor, fake an award, or change the two authored egg poses.
    static func attentive(_ p: PetPose, amount: Double) -> PetPose {
        let a=min(1,max(0,amount))
        guard a>0.001 else {return p}
        return .init(lean:p.lean,gaze:p.gaze,
                     finDeflection:p.finDeflection+(1-p.finDeflection)*0.15*a,
                     eyelidClosure:p.eyelidClosure+(1-p.eyelidClosure)*0.10*a,
                     bellyCompression:p.bellyCompression,attention:p.attention,
                     breathing:p.breathing,cheekPuff:p.cheekPuff)
    }
}


/// A visual receipt, not a cooldown clock. The domain owns the actual remaining time.
/// Its events are sent only from a real, earned animation and accepted fresh head contact.
struct CooldownMoon {
    static let duration=1.9
    static let reminderGap=4.0
    private var eligibleFrom:Double?
    private var pendingAnchor:CGPoint?
    private var visible:(start:Double,point:CGPoint)?
    private var nextReminder:Double = -.infinity
    mutating func reset(){self=Self()}
    // Hard interruption must not replay a pending receipt. A later *fresh* head touch
    // can still ask for a reminder during the very same genuine cooldown.
    mutating func abort(){pendingAnchor=nil;visible=nil}
    mutating func earned(anchor:CGPoint,began:Double,duration:Double) {
        reset()
        guard began.isFinite,duration.isFinite,duration>0,anchor.x.isFinite,anchor.y.isFinite else{return}
        eligibleFrom=began+duration;pendingAnchor=anchor
    }
    mutating func completed(at t:Double) {
        guard t.isFinite,let due=eligibleFrom,t>=due-0.000_001,let anchor=pendingAnchor else{return}
        pendingAnchor=nil
        // A sleeping/stalled render loop cannot mint a late receipt.
        guard t<due+Self.duration else{return}
        offer(anchor:anchor,start:due)
    }
    mutating func freshRevisit(anchor:CGPoint,at t:Double,remaining:Double) {
        guard let first=eligibleFrom,t.isFinite,remaining.isFinite,remaining>0,
              t>=first,t>=nextReminder,anchor.x.isFinite,anchor.y.isFinite else{return}
        offer(anchor:anchor,start:t)
    }
    private mutating func offer(anchor:CGPoint,start:Double) {
        visible=(start,anchor);nextReminder=start+Self.duration+Self.reminderGap
    }
    mutating func frame(at t:Double,remaining:Double)->(anchor:CGPoint,opacity:CGFloat)? {
        guard remaining.isFinite,remaining>0 else{reset();return nil}
        guard let v=visible else{return nil}
        let age=t-v.start
        guard t.isFinite,age>=0,age<Self.duration else{visible=nil;return nil}
        let x=min(1,max(0,(age-1.2)/(Self.duration-1.2)))
        return (v.point,CGFloat(1-x*x*(3-2*x)))
    }
}

/// The ordinary rendering clock samples this latch; off-window input never reaches it.
struct MinimalCueRhythm {
    private var kind:RubBubbleCue.Kind?
    private var since:Double = 0
    private var lastPrompt:Double = -.infinity
    private var allowed=false
    mutating func shows(_ cue:RubBubbleCue,at t:Double)->Bool {
        let changed=kind != cue.kind
        if changed {kind=cue.kind;since=t;allowed=false}
        let age=max(0,t-since)
        switch cue.kind {
        case .meeting:return age<0.85
        case .rubbing,.cooldown,.bellyWaves:return true
        case .paused:return cue.ticks>0 && age<0.75
        case .turn,.slower,.edge,.reland:
            let delay:Double = cue.kind == .edge ? 0.08 : (cue.kind == .slower ? 0.12 : 0.18)
            if !allowed,age>=delay,t-lastPrompt>=1.20 {allowed=true;lastPrompt=t}
            return allowed && t-lastPrompt<1.0
        }
    }
}

@MainActor private final class RubHUDPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}

/// A single continuous outline: the tail is part of the path itself (no interior hairline).
/// These coordinates are in AppKit's bottom-up space. The 34×24 pt frame includes the tail.
enum RubTail:CaseIterable {
    case down, up, left, right
    static func towards(pet:CGRect,from f:CGRect)->Self {
        if f.maxY <= pet.minY && f.maxX>=pet.minX && f.minX<=pet.maxX {return .up}
        if f.minY >= pet.maxY && f.maxX>=pet.minX && f.minX<=pet.maxX {return .down}
        if f.maxX <= pet.minX {return .right}
        if f.minX >= pet.maxX {return .left}
        return f.midY >= pet.midY ? .down:.up
    }
    func body(in b:CGRect)->CGRect {
        let r=b.insetBy(dx:0.8,dy:0.8), t:CGFloat=3.8
        switch self {
        case .down:return CGRect(x:r.minX,y:r.minY+t,width:r.width,height:r.height-t)
        case .up:return CGRect(x:r.minX,y:r.minY,width:r.width,height:r.height-t)
        case .left:return CGRect(x:r.minX+t,y:r.minY,width:r.width-t,height:r.height)
        case .right:return CGRect(x:r.minX,y:r.minY,width:r.width-t,height:r.height)
        }
    }
    func outline(in b:CGRect)->NSBezierPath {
        let vertical=self == .up || self == .down
        let w=vertical ? b.width:b.height, h=vertical ? b.height:b.width
        let l:CGFloat=0.8,r=w-0.8,d:CGFloat=4.6,u=h-0.8,rad=min(7.5,(u-d)/2)
        let t=w/2, k:CGFloat=0.55228475
        func p(_ x:CGFloat,_ y:CGFloat)->CGPoint {
            switch self {
            case .down:CGPoint(x:b.minX+x,y:b.minY+y)
            case .up:CGPoint(x:b.minX+x,y:b.maxY-y)
            case .left:CGPoint(x:b.minX+y,y:b.minY+x)
            case .right:CGPoint(x:b.maxX-y,y:b.minY+x)
            }
        }
        let a=NSBezierPath()
        a.move(to:p(l+rad,d));a.line(to:p(t-4,d))
        a.curve(to:p(t-2.1,d-0.8),controlPoint1:p(t-3,d),controlPoint2:p(t-2.6,d-0.3))
        a.line(to:p(t+0.5,1.1))
        a.curve(to:p(t+1.9,1.4),controlPoint1:p(t+1,0.65),controlPoint2:p(t+1.6,0.75))
        a.line(to:p(t+2.8,d-0.8))
        a.curve(to:p(t+4.5,d),controlPoint1:p(t+3,d-0.25),controlPoint2:p(t+3.6,d))
        a.line(to:p(r-rad,d));a.curve(to:p(r,d+rad),controlPoint1:p(r-rad+k*rad,d),controlPoint2:p(r,d+rad-k*rad))
        a.line(to:p(r,u-rad));a.curve(to:p(r-rad,u),controlPoint1:p(r,u-rad+k*rad),controlPoint2:p(r-rad+k*rad,u))
        a.line(to:p(l+rad,u));a.curve(to:p(l,u-rad),controlPoint1:p(l+rad-k*rad,u),controlPoint2:p(l,u-rad+k*rad))
        a.line(to:p(l,d+rad));a.curve(to:p(l+rad,d),controlPoint1:p(l,d+rad-k*rad),controlPoint2:p(l+rad-k*rad,d))
        a.close();return a
    }
}

@MainActor final class RubBubbleArt:NSView {
    var cue:RubBubbleCue? {didSet {if oldValue != cue {needsDisplay=true}}}
    var tail:RubTail = .down {didSet {if oldValue != tail {needsDisplay=true}}}
    private var glyphs:[String:NSImage]=[:]
    override var acceptsFirstResponder:Bool {false}
    override func hitTest(_ point:NSPoint)->NSView?{nil}
    override func draw(_ dirtyRect:NSRect) {
        guard let cue else{return}
        let outline=tail.outline(in:bounds), box=tail.body(in:bounds)
        NSColor.controlBackgroundColor.setFill();outline.fill()
        NSColor.labelColor.withAlphaComponent(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 0.65:0.30).setStroke()
        outline.lineWidth=0.9;outline.lineJoinStyle = .round;outline.stroke()
        if cue.kind == .bellyWaves {
            // Simple water ripples, not a second heart/progress bar. The number of
            // curved strokes remains legible in monochrome and Increase Contrast.
            let n=min(3,max(1,cue.ticks))
            let ink=NSColor(name:nil,dynamicProvider:{ap in
                let dark=ap.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
                return dark ? NSColor(srgbRed:0.44,green:0.84,blue:0.84,alpha:1) :
                              NSColor(srgbRed:0.05,green:0.42,blue:0.44,alpha:1)
            })
            ink.setStroke()
            for i in 0..<n {
                let y=box.midY+CGFloat(n-1)*2.10-CGFloat(i)*4.20
                let w:CGFloat=5.1+CGFloat(i)*1.25,x=box.midX
                let path=NSBezierPath();path.lineWidth=NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1.95:1.65
                path.lineCapStyle = .round;path.move(to:.init(x:x-w,y:y-0.1))
                path.curve(to:.init(x:x,y:y),controlPoint1:.init(x:x-w*0.66,y:y+1.95),controlPoint2:.init(x:x-w*0.34,y:y+1.95))
                path.curve(to:.init(x:x+w,y:y+0.1),controlPoint1:.init(x:x+w*0.34,y:y-1.95),controlPoint2:.init(x:x+w*0.66,y:y-1.95))
                path.stroke()
            }
            return
        }
        if let symbol=cue.guideSymbol {
            if glyphs[symbol]==nil,let base=NSImage(systemSymbolName:symbol,accessibilityDescription:cue.title) {
                let config=NSImage.SymbolConfiguration(pointSize:12,weight:.medium)
                glyphs[symbol]=base.withSymbolConfiguration(config.applying(.init(paletteColors:[cue.kind == .cooldown ? .systemIndigo : .labelColor])))
            }
            if let g=glyphs[symbol] {
                let factor=min(17/max(g.size.width,1),12.5/max(g.size.height,1))
                let w=g.size.width*factor,h=g.size.height*factor
                g.draw(in:CGRect(x:box.midX-w/2,y:box.midY-h/2,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1)
            }
            return
        }
        // Hollow on acquisition; the frozen fill/outline are also used for the release fade.
        let x=box.midX-7,y=box.midY-6,w=14.0,h=12.0
        func v(_ a:Double,_ b:Double)->CGPoint {CGPoint(x:x+a*w,y:y+b*h)}
        let heart=NSBezierPath();heart.move(to:v(0.5,0))
        heart.curve(to:v(0.02,0.69),controlPoint1:v(0.42,0.13),controlPoint2:v(-0.02,0.47))
        heart.curve(to:v(0.5,0.83),controlPoint1:v(0.04,1.01),controlPoint2:v(0.39,1.10))
        heart.curve(to:v(0.98,0.69),controlPoint1:v(0.61,1.10),controlPoint2:v(0.96,1.01))
        heart.curve(to:v(0.5,0),controlPoint1:v(1.02,0.47),controlPoint2:v(0.58,0.13));heart.close()
        let ink = cue.ticks == 0 ? NSColor.labelColor.withAlphaComponent(0.82) : NSColor.systemPink
        if cue.ticks>0 {
            NSGraphicsContext.saveGraphicsState();heart.addClip()
            ink.setFill();NSBezierPath(rect:CGRect(x:x-1,y:y-1,width:w+2,height:1+h*Double(cue.ticks)/36)).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        ink.setStroke();heart.lineWidth=1.5;heart.lineJoinStyle = .round;heart.stroke()
    }
}
@MainActor final class PetRubBubble {
    // Point size stays fixed across display presets; no click target competes with the forehead.
    static let size=CGSize(width:34,height:24)
    private var rhythm=MinimalCueRhythm()
    static let key="PuffPuffRubBubbles"
    static func enabled(in d:UserDefaults)->Bool {d.object(forKey:key)==nil || d.bool(forKey:key)}
    private var panel:RubHUDPanel?
    private let art=RubBubbleArt(frame:.init(origin:.zero,size:size))
    var visibleCue:RubBubbleCue? {panel?.isVisible==true ? art.cue:nil}
    var nativeWindow:NSWindow? {panel}
    static func placement(pet:CGRect,workArea:CGRect,avoiding:[CGRect],size:CGSize=PetRubBubble.size,belly:Bool=false)->CGRect? {
        let space=workArea.insetBy(dx:4,dy:4),s=size,gap=3.0
        guard space.width>=s.width,space.height>=s.height else{return nil}
        let x=pet.midX-s.width/2,y=pet.midY-s.height/2
        let low=pet.minY+0.32*pet.height-s.height/2
        let candidates=belly ? [CGPoint(x:pet.maxX+gap,y:low),CGPoint(x:pet.minX-s.width-gap,y:low),
                                CGPoint(x:x,y:pet.minY-s.height-gap)] :
                       [CGPoint(x:x,y:pet.maxY+gap),CGPoint(x:x,y:pet.minY-s.height-gap),
                        CGPoint(x:pet.maxX+gap,y:y),CGPoint(x:pet.minX-s.width-gap,y:y)]
        for p in candidates {
            let o=CGPoint(x:min(max(p.x.rounded(),space.minX),space.maxX-s.width),y:min(max(p.y.rounded(),space.minY),space.maxY-s.height))
            let frame=CGRect(origin:o,size:s)
            if !frame.intersects(pet.insetBy(dx:-1,dy:-1)) && !avoiding.contains(where:{$0.intersects(frame)}) {return frame}
        }
        return nil
    }
    private func dismiss() {
        if let panel,panel.isVisible {panel.orderOut(nil)}
        // An invisible bubble is not an animation target. Once reset, do not
        // resend the same opacity to AppKit for every idle or unrelated frame.
        if let panel,panel.alphaValue != 1 {panel.alphaValue=1}
        if art.cue != nil {art.cue=nil}
    }
    func hide(){rhythm=MinimalCueRhythm();dismiss()}
    func update(_ cue:RubBubbleCue?,render:NSPanel,avoiding:[CGRect],opacity:CGFloat=1,isFading:Bool=false) {
        guard let cue,render.isVisible,let screen=render.screen,opacity.isFinite,opacity>0 else{hide();return}
        if isFading {
            // Only a frozen, already-presented heart or wave may trail a real release.
            guard cue.guideSymbol == nil else{hide();return}
        } else if !rhythm.shows(cue,at:ProcessInfo.processInfo.systemUptime) {dismiss();return}
        let obstacles = PetWindowOwnership.recoveryObstacles(render:render,grip:nil) ?? []
        guard let f=Self.placement(pet:render.frame,workArea:screen.visibleFrame,avoiding:avoiding + obstacles,size:cue.size,belly:cue.kind == .bellyWaves) else{dismiss();return}
        let p:RubHUDPanel
        if let panel {p=panel}
        else {
            p=RubHUDPanel(contentRect:f,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            p.title="PuffPuff Rub Bubble";p.isReleasedWhenClosed=false;p.isOpaque=false;p.backgroundColor = .clear
            p.hasShadow=false;p.hidesOnDeactivate=false;p.ignoresMouseEvents=true;p.animationBehavior = .none
            p.becomesKeyOnlyIfNeeded=true;p.level=render.level;p.collectionBehavior=render.collectionBehavior.union(.ignoresCycle)
            p.setAccessibilityElement(false);art.setAccessibilityElement(false);p.contentView=art;panel=p
        }
        if p.frame != f {p.setFrame(f,display:false)}
        art.tail=RubTail.towards(pet:render.frame,from:f)
        if art.cue != cue {art.cue=cue}
        let alpha = min(1,opacity)
        if p.alphaValue != alpha {p.alphaValue=alpha}
        // Unlike another floating app, this panel is BELOW the render panel, and its
        // whole rectangular window remains OUTSIDE that panel. It cannot veto a hit.
        if !p.isVisible {p.order(.below,relativeTo:render.windowNumber)}
    }
}
