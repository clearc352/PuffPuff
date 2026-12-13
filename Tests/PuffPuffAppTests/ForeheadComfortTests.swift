import AppKit
import simd
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

@MainActor struct ForeheadComfortTests {
    // Frozen Cheek Ripples raw landing rule. The underlying nearest triangle,
    // projection and screen samples are identical on the two sides of the comparison.
    private func oldLanding(_ hit:PetSurfaceHit)->Bool {
        if hit.pettingHead != nil {return true}
        switch hit { case .continuationBrow, .bridge(_,.near): return true; default: return false }
    }

    @Test func broaderContinuousLandingPatchOnBothViewsOfAllFourSizes() throws {
        let r=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for size in PetDisplayScale.allCases {
            let scene=try CompactPetScene(size:size.windowSize,extent:0.44,restingYaw:.pi/15,
                asset:r.appendingPathComponent("model/PufferRuntime.usdz"))
            for yaw in [-0.46,0.46] {
                scene.apply(.rest,heading:yaw-IdleFacing.authoredYaw,hoverX:0,mouth:.rest)
                var old=0, current=0, conflicts=0
                var path:[CGPoint]=[]
                for y in stride(from:0,to:Int(size.windowSize.height),by:2) {
                    var lane:[CGPoint]=[], kinds:[PetSurfaceHit]=[]
                    func inspectLane() {
                        guard let mid=kinds.firstIndex(where:{ if case .upperForehead=$0 {return true};return false }),
                              let oldIndex=kinds.indices.min(by:{i,j in
                                let a=oldLanding(kinds[i]) ? abs(i-mid):Int.max
                                let b=oldLanding(kinds[j]) ? abs(j-mid):Int.max
                                return a<b
                              }),oldLanding(kinds[oldIndex]) else{return}
                        let segment=Array(lane[min(mid,oldIndex)...max(mid,oldIndex)])
                        if segment.count>path.count {path=oldIndex<mid ? segment:Array(segment.reversed())}
                    }
                    for x in stride(from:0,to:Int(size.windowSize.width),by:2) {
                        let q=CGPoint(x:x,y:y)
                        var p:SIMD3<Float>?
                        let hit=scene.hit(q,bellyPoint:&p)
                        if oldLanding(hit) {old+=1}
                        if hit.rubSurface.pettingHead != nil {
                            current+=1
                            if hit.eye != nil || hit.fin != nil || hit == .snout || hit == .empty ||
                               BellyCheekPatch.horizontal(hit,p) != nil {conflicts+=1}
                            lane.append(q);kinds.append(hit)
                        } else if !lane.isEmpty {inspectLane();lane=[];kinds=[]}
                    }
                    if !lane.isEmpty {inspectLane()}
                }
                print("FOREHEAD footprint",size.rawValue,yaw,"Cheek Ripples/new",old,current,
                      "2pt grid; protected conflicts",conflicts,"continuous lane pts",path.count)
                #expect(Double(current)>1.20*Double(old) && conflicts==0)
                #expect(path.count>=3)
                guard let start=path.first,let end=path.last else{continue}
                var g=ForeheadRetention(), s=HeadPettingSession(crescendo:true)
                var lost=0
                for i in 0..<215 {
                    let phase=(1-cos(Double(i)*2 * .pi/44))/2
                    let q=CGPoint(x:start.x+(end.x-start.x)*phase,y:start.y)
                    let h=scene.hit(q).rubSurface, t=100+Double(i)/60
                    let finger=TouchContact(identity:51,x:0.43+phase*0.042,y:0.50)!
                    let value=g.sample(finger,h,point:q,at:t,scale:size,new:i==0,eligible:true,
                                       provenRub:s.progressState == .qualifiedBout)
                    if value==nil {lost+=1}
                    _=s.consume(.init(uptime:t,contact:finger),headHit:value,allowsFeedback:true,
                                pauseAtEdge:g.isSuspended || g.resumed)
                }
                #expect(lost==0 && s.hasActiveContact && s.qualifyingBouts==1 && s.qualifyingSeconds>2)
                var direct=ForeheadRetention()
                let h=scene.hit(end)
                #expect(!oldLanding(h) && !h.acceptsPointer)
                #expect(direct.sample(TouchContact(identity:72,x:0.4,y:0.5),h.rubSurface,point:end,
                                      at:120,scale:size,new:true,eligible:true) != nil)
            }
        }
    }

    @Test func slowTurnCanReturnAcrossTheOutlineWithoutBankingAGapOrANewOnset() throws {
        for size in PetDisplayScale.allCases {
            for kind in [PetSurfaceHit.empty,.foreheadMargin] {
                let factor=CGFloat(size.rawValue)/100
                let a=CGPoint(x:50,y:50), b=CGPoint(x:50+max(9,13*factor),y:50)
                let brow=PetSurfaceHit.upperForehead(0.5).rubSurface
                var g=ForeheadRetention(),s=HeadPettingSession(crescendo:true),i=0
                func step(_ hit:PetSurfaceHit,_ q:CGPoint,new:Bool=false)->Bool {
                    let t=100+Double(i)/60
                    let c=TouchContact(identity:7,x:0.5+0.026*sin(Double(i)*2 * .pi/45),y:0.5)!
                    i+=1
                    let h=g.sample(c,hit,point:q,at:t,scale:size,new:new,eligible:true,
                                   provenRub:s.progressState == .qualifiedBout)
                    return s.consume(.init(uptime:t,contact:c),headHit:h,allowsFeedback:true,
                                     pauseAtEdge:g.isSuspended || g.resumed)
                }
                for i in 0..<111 {_=step(brow,a,new:i==0)}
                let earned=s.qualifyingSeconds
                #expect(g.extended && earned>1 && s.qualifyingBouts==1)
                // Outside the old 5–8pt / 0.28s envelope. A turnaround remembers
                // the finger but pays no score, feedback or celebration.
                for _ in 0..<21 {#expect(!step(kind,b) && g.isSuspended)}
                #expect(s.qualifyingSeconds==earned && s.celebrationGeneration==0)
                #expect(!step(brow,a) && g.resumed && s.qualifyingSeconds==earned)
                for _ in 0..<78 {_=step(brow,a)}
                #expect(s.qualifyingSeconds>earned+0.55 && s.qualifyingBouts==1)
                for _ in 0..<31 {_=step(kind,b)}
                _=step(brow,a)
                #expect(!s.hasActiveContact)
            }
        }
    }

    @Test func freshMarginEyeNoseAndRealOwnershipLossNeverGrantGrace(){
        let raw=PetSurfaceHit.upperForehead(0.4), c=TouchContact(identity:4,x:0.4,y:0.5)!
        let a=CGPoint(x:12,y:14)
        for hard:PetSurfaceHit in [.eye(.left),.eye(.right),.snout,.bridge(0,.blank),.fin(.left),.belly(0),.other] {
            var g=ForeheadRetention()
            #expect(g.sample(c,raw.rubSurface,point:a,at:5,scale:.mini,new:true,eligible:true) != nil)
            #expect(g.sample(c,hard.rubSurface,point:a,at:5.01,scale:.mini,new:false,eligible:true)==nil && !g.isSuspended)
            #expect(g.sample(c,raw.rubSurface,point:a,at:5.02,scale:.mini,new:false,eligible:true)==nil)
        }
        var g=ForeheadRetention()
        #expect(g.sample(c,.foreheadMargin,point:a,at:3,scale:.mini,new:true,eligible:true)==nil)
        #expect(g.sample(c,raw.rubSurface,point:a,at:4,scale:.mini,new:true,eligible:true) != nil)
        #expect(g.sample(c,.foreheadMargin,point:a,at:4.02,scale:.mini,new:false,eligible:true)==nil && g.isSuspended)
        #expect(g.sample(c,.foreheadMargin,point:a,at:4.04,scale:.mini,new:false,eligible:false)==nil && !g.isSuspended)
        #expect(g.sample(c,raw.rubSurface,point:a,at:4.06,scale:.mini,new:false,eligible:true)==nil)
    }
}

extension ForeheadComfortTests {
    @Test func visibleArchIsContinuousThroughUpperBridgeAndBothTemples() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for size in PetDisplayScale.allCases {
            let s = Double(size.rawValue) / 40
            let scene = try CompactPetScene(size: size.windowSize, extent: 0.44, restingYaw: .pi/15,
                asset: root.appendingPathComponent("model/PufferRuntime.usdz"))
            for yaw in [-0.46, 0.46] {
                scene.apply(.rest, heading: yaw-IdleFacing.authoredYaw, hoverX: 0, mouth: .rest)
                func point(_ x: Double, _ y: Double) -> CGPoint {
                    CGPoint(x: s * (yaw < 0 ? x : 120 - x), y: s*y)
                }
                // At 40%, this is a 50 pt continuous path immediately above the eyes.
                // A narrow band at the old bridge/outer brow seam must not break it.
                for i in 0...100 {
                    #expect(scene.hit(point(32 + 0.5*Double(i), 64)).rubSurface.pettingHead != nil)
                }
                for i in 0...20 {
                    let hit = scene.hit(point(36, 60 + 0.25*Double(i)))
                    #expect(hit.rubSurface.pettingHead != nil)
                }
                // Fresh contacts and actual reversals on the bridge, above the
                // near eye, and at the temple; use the real scorer, not a rectangle.
                for (x, y) in [(38.0, 61.2), (60.0, 64.35), (78.0, 63.4)] {
                    var gate = ForeheadRetention(), state = HeadPettingSession(crescendo: true)
                    var interruptions = 0
                    for i in 0..<156 {
                        let t = Double(i) / 60, wave = sin(8*t)
                        let q = point(x + 2.8*wave, y)
                        let hit = scene.hit(q).rubSurface
                        let c = TouchContact(identity: 2, x: 0.5 + 0.03*wave, y: 0.5)!
                        let v = gate.sample(c, hit, point: q, at: t+100, scale: size,
                                            new: i == 0, eligible: true, provenRub: state.progressState == .qualifiedBout)
                        if v == nil || gate.isSuspended {interruptions += 1}
                        _ = state.consume(.init(uptime: t+100, contact: c), headHit: v, allowsFeedback: false)
                    }
                    #expect(interruptions == 0 && state.qualifyingBouts == 1 && state.qualifyingSeconds > 2)
                }
            }
        }
    }

    @Test func browGuardsOpenAndBlinkingEyesWithoutChangingThePointerHandle() {
        for side: Float in [-1, 1] {
            let upperLid = SIMD3<Float>(0.38, 0.095, side*0.21)
            let look = SIMD2<Float>(0, 1)
            #expect(PetSurfaceHit.body(upperLid, look: look).eye != nil)
            #expect(PetSurfaceHit.body(upperLid, closure: 1, look: look).rubSurface.pettingHead == nil)
            let moved = SIMD3<Float>(0.38, 0.069, side*0.156)
            #expect(PetSurfaceHit.body(moved, gaze: side, closure: 1, eyeEligible: false).rubSurface.pettingHead == nil)
            let temple = SIMD3<Float>(0.19, 0.082, side*0.34)
            let h = PetSurfaceHit.body(temple)
            #expect(h.rubSurface.pettingHead != nil && !h.acceptsPointer && h.dragHead == nil)
            #expect(PetSurfaceHit.body(temple, canSeeFront: false).rubSurface.pettingHead == nil)
        }
        let bridge = PetSurfaceHit.body([0.43, 0.075, 0.014])
        #expect(bridge.dragHead != nil && bridge.pettingHead == nil && bridge.rubSurface.pettingHead != nil)
        let lower = PetSurfaceHit.body([0.43, 0.045, 0.014])
        #expect(lower.dragHead != nil && lower.rubSurface.pettingHead == nil)
    }
}
