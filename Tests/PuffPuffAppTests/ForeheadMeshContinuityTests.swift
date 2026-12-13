import Foundation
import AppKit
import simd
import Testing
@testable import PuffPuffApp
import PuffPuffInteraction

/// Uses the shipped USDZ, ray picker and actual pose. No screen, pointer or trackpad is
/// read or injected. The reference gate is frozen from the previous isolated build.
@MainActor
struct ForeheadMeshContinuityTests {
    private struct Lane {
        let edge:Int, y:Int, dir:Int, outer:Int
        func p(_ u:Double,_ f:Double)->CGPoint {CGPoint(x:(Double(edge)+Double(dir)*u)*f,y:Double(y)*f)}
    }
    private func lane(_ scene:CompactPetScene,_ f:Double)->Lane? {
        func near(_ h:PetSurfaceHit)->Bool {if case .continuationBrow = h{return true};return false}
        var best:Lane?
        for y in stride(from:202,through:144,by:-2) {
            let row=(0...300).map{scene.hit(CGPoint(x:Double($0)*f,y:Double(y)*f))}
            for x in 35...250 where row[x].pettingHead != nil {
                for d in [-1,1] where near(row[x+d]) {
                    guard (0...23).allSatisfy({row[x-d*$0].pettingHead != nil}) else{continue}
                    var n=1
                    while n<18 && near(row[x+d*(n+1)]) {n+=1}
                    if n>(best?.outer ?? 0) {best=Lane(edge:x,y:y,dir:d,outer:n)}
                }
            }
        }
        return best
    }

    @Test func sameVisibleMeshAndRealScoringAcrossFourSizes() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for size in PetDisplayScale.allCases {
            let f=Double(size.rawValue)/100
            let scene=try CompactPetScene(size:size.windowSize,extent:0.44,restingYaw:.pi/15,asset:root.appendingPathComponent("model/PufferRuntime.usdz"))
            scene.apply(.rest,heading:0,hoverX:0,mouth:.rest)
            let l=try #require(lane(scene,f)); #expect(l.outer>=3)
            for trace in 0...2 {
                let loose=trace==2
                var current=ForeheadRetention(),previous=PreRefinementRetention()
                var a=HeadPettingSession(crescendo:true),b=HeadPettingSession(crescendo:true)
                var lostOld=0,lostNew=0, softFrames=0,clock=100.0
                for bout in 1...2 {
                    // The shorter second contact deliberately cannot pay for a
                    // lost first bout on its own, even with the more responsive scorer.
                    let frames = bout == 1 ? 252 : 159
                    for i in 0..<frames {
                        let t=Double(i)/60
                        let wave = -13.0 + 8*cos(2 * .pi * t/0.75)
                        var u=wave
                        if trace != 0,bout==1,t>=1.5 {
                            let dt=t-1.5, hold=loose ? 0.87 : 0.19, peak=min(Double(l.outer)-0.25,7.5)
                            if dt<0.17 {u = -5+(peak+5)*dt/0.17}
                            else if dt<0.17+hold {u=peak*(0.82+0.18*cos((dt-0.17)*2 * .pi/0.58))}
                            else if dt<0.34+hold {u = peak+(-5-peak)*(dt-0.17-hold)/0.17}
                            else {u = -13+8*cos((dt-0.34-hold)*2 * .pi/0.75)}
                        }
                        let p=l.p(u,f),h=scene.hit(p)
                        // The old gate sees exactly the same core/rim as the new gate;
                        // never rely on a synthetic head hit or the new extended classifier.
                        if h.pettingHead==nil {
                            guard case .continuationBrow = h else {Issue.record("path includes a non-brow surface: \(String(describing:h))");return}
                            softFrames+=1
                        }
                        let contact=try #require(TouchContact(identity:bout,x:0.5+u*0.002,y:0.5))
                        let n=current.sample(contact,h,point:p,at:clock,scale:size,new:i==0,eligible:true,provenRub:a.progressState == .qualifiedBout)
                        let o=previous.sample(contact,h,point:p,at:clock,scale:size,new:i==0,eligible:true,provenRub:b.progressState == .qualifiedBout)
                        if n==nil && a.hasActiveContact && !current.isSuspended {lostNew+=1}
                        if o==nil && b.hasActiveContact {lostOld+=1}
                        let s=TouchSnapshot(uptime:clock,contact:contact)
                        _=a.consume(s,headHit:n,allowsFeedback:false,pauseAtEdge:current.isSuspended || current.resumed)
                        _=b.consume(s,headHit:o,allowsFeedback:false)
                        clock+=1/60.0
                    }
                    let lift=TouchSnapshot(uptime:clock,end:.released)
                    _=a.consume(lift,headHit:nil,allowsFeedback:false)
                    _=b.consume(lift,headHit:nil,allowsFeedback:false)
                    current.close();previous.close();clock+=0.12
                }
                print("BROW mesh",size.rawValue,trace==0 ? "interior":(loose ? "wide":"gentle"),"visible edge samples",softFrames,"drops old/new",lostOld,lostNew,"eggs old/new",b.celebrationGeneration,a.celebrationGeneration)
                #expect(lostNew==0 && a.celebrationGeneration==1 && a.qualifyingBouts==2)
                if trace==0 {#expect(softFrames==0 && lostOld==0 && b.celebrationGeneration==1)}
                else {#expect(softFrames>=8 && lostOld==1 && b.celebrationGeneration==0)}
            }
        }
    }
}

private struct PreRefinementRetention {
    private var finger:Int?, anchor=CGPoint.zero, lastStrict = -Double.infinity
    private var lastSample = -Double.infinity, lastMotion = -Double.infinity, moveAt = -Double.infinity
    private var touchAnchor=SIMD2<Double>.zero
    private(set) var extended = false
    private(set) var edge=false
    private(set) var softEntries=0
    mutating func reset(){self=Self()}
    mutating func close(){finger=nil;edge=false;extended=false;lastMotion = -.infinity}
    func resolve(_ hit:PetSurfaceHit,point:CGPoint,at now:Double,scale:PetDisplayScale)->Double?{
        guard finger != nil,(-0.001...0.16).contains(now-lastSample) else{return nil}
        if let v=hit.pettingHead{return v}
        let v: Double
        switch hit {
        case .continuationBrow(let direction), .bridge(let direction,.near): v = direction
        case .extendedBrow(let direction) where extended: v = direction
        case .bridge(let direction,.far) where extended: v = direction
        default: return nil
        }
        guard (0...(extended ? 0.58 : 0.33)).contains(now-lastStrict),
              (0...0.115).contains(now-lastMotion) else{return nil}
        let d=Double(scale.rawValue)/100
        guard hypot(point.x-anchor.x,point.y-anchor.y)<=(extended ? 22 : 12)*d else{return nil}
        return v
    }
    mutating func sample(_ c:TouchContact?,_ hit:PetSurfaceHit,point:CGPoint,at t:Double,scale:PetDisplayScale,new:Bool,eligible:Bool,provenRub:Bool=false)->Double?{
        guard let c,eligible,t.isFinite else{close();return nil}
        let p=SIMD2(c.x,c.y)
        if new{
            close()
            guard let v=hit.pettingHead else{return nil}
            finger=c.identity;anchor=point;lastStrict=t;lastSample=t;touchAnchor=p;moveAt=t
            return v
        }
        guard finger==c.identity,t>lastSample,t-lastSample<=0.16 else{close();return nil}
        lastSample=t
        let dt=t-moveAt,dist=simd_length(p-touchAnchor)
        if dist>=0.0028 && dt>0{
            lastMotion = dt<=0.11 && (0.026...0.85).contains(dist/dt) ? t : -.infinity
            moveAt=t;touchAnchor=p
        }else if dt>=0.12{lastMotion = -.infinity;moveAt=t;touchAnchor=p}
        if let v=hit.pettingHead{
            // Only corroborated back-and-forth on the original patch arms wider continuity.
            // Soft samples can never upgrade themselves or move this strict anchor.
            if provenRub, (0...0.115).contains(t-lastMotion) { extended = true }
            anchor=point;lastStrict=t;edge=false;return v
        }
        guard let v=resolve(hit,point:point,at:t,scale:scale) else{close();return nil}
        if !edge {softEntries+=1};edge=true;return v
    }
}

