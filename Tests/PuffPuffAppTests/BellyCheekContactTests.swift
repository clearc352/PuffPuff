import AppKit
import Testing
import simd
import PuffPuffInteraction
@testable import PuffPuffApp

struct BellyCheekContactTests {
    @Test func boundedByLastVerifiedFingerLocationTimeAndSafeSkin() {
        var lease=BellyEdgeContact()
        lease.verified(5,point:.init(x:10,y:10),at:1)
        let check299=lease.mayPause(5,at:.init(x:14,y:10),time:1.07,scale:.mini,near:true);#expect(check299)
        let check386=lease.mayPause(5,at:.init(x:16,y:10),time:1.08,scale:.mini,near:true);#expect(!check386)
        let check474=lease.mayPause(6,at:.init(x:10,y:11),time:1.08,scale:.mini,near:true);#expect(!check474)
        let check562=lease.mayPause(5,at:.init(x:10,y:10),time:1.08,scale:.mini,near:false);#expect(!check562)
        let check651=lease.mayPause(5,at:.init(x:10,y:10),time:1.181,scale:.mini,near:true);#expect(!check651)
        #expect(!lease.recent(.nan))
    }
    @Test func retainedScoreAndTurnsNeverBridgeTheMissingTimeOrDistance() {
        var s=BellyTickleSession()
        for i in 0...58 {
            let t=Double(i)/60
            s.consume(.init(uptime:t,contact:.init(identity:2,x:0.5+0.035*sin(t*7),y:0.5)),verifiedRaw:true)
        }
        let prev=(s.seconds,s.turns),c=TouchContact(identity:2,x:0.79,y:0.36)!
        #expect(prev.0>0.6)
        s.rebase(c,at:1.12);s.consume(.init(uptime:1.12,contact:c),verifiedRaw:true)
        #expect(s.seconds==prev.0);#expect(s.turns==prev.1)
        for i in 1...20 {
            let t=Double(i)/60
            s.consume(.init(uptime:1.12+t,contact:.init(identity:2,x:0.79-0.08*t,y:0.36)),verifiedRaw:true)
        }
        #expect(s.seconds>prev.0 && s.seconds<prev.0+0.34)
        s.interrupt();#expect(s.seconds==0)
    }
    @Test @MainActor func fourSizesBothFacingsHaveARealContinuousCheekBellyCorridor() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for scale in PetDisplayScale.allCases {
            let d=scale.windowSize,sc=try CompactPetScene(size:d,extent:0.44,restingYaw:.pi/15,asset:root.appendingPathComponent("model/PufferRuntime.usdz"))
            for pose in [-0.48,0.48] {
                sc.apply(.rest,heading:pose,hoverX:0,mouth:.rest)
                let step=scale.rawValue>=80 ? 2:1,w=Int(d.width)/step,h=Int(d.height)/step
                var typ=[UInt8](repeating:0,count:w*h),old=0,added=0,protected=0
                for y in 0..<h {for x in 0..<w {
                    var p:SIMD3<Float>?
                    let hit=sc.hit(.init(x:x*step,y:y*step),bellyPoint:&p),ok=BellyCheekPatch.horizontal(hit,p) != nil
                    if hit.belly != nil {typ[y*w+x]=1;old+=1}
                    else if ok {if hit != .other || p==nil { Issue.record("not actual skin") };typ[y*w+x]=2;added+=1}
                    else if hit.eye != nil || hit.pettingHead != nil || hit.fin != nil || hit == .snout || hit == .empty {protected+=1}
                }}
                var arm=0,width=0,rows=0
                for y in 1..<h-1 {
                    var row=0
                    for x in 1..<w-1 where typ[y*w+x]==2 {
                        row+=1
                        if [1,-1,w,-w].contains(where:{typ[y*w+x+$0]==1}) {arm+=1}
                    }
                    if row>0 {rows+=1};width=max(width,row)
                }
                print("CHEEK-GRID",scale.rawValue,pose,"oldArea",old*step*step,"newArea",(old+added)*step*step,"cheekArea",added*step*step,"seamEdges",arm,"span",width*step,"rows",rows*step,"protected samples",protected)
                #expect(added*step*step>50);#expect(arm>=5);#expect(width*step>=7);#expect(rows*step>=4)
            }
        }
    }
}
