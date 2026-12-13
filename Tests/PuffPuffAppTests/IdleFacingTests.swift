import Foundation
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

struct IdleFacingTests {
    @Test func pairShuffleHasNaturalHoldsBalancedSidesAndNoFrameJitter() {
        var extremes = [1.0, 0.0], starts = Set<Bool>(), sampleMaxGap = 0.0
        for seed in 0..<24 {
            var face = IdleFacing(seed: UInt64(seed))
            starts.insert(face.yaw>0)
            var counts=[0,0], missing=[0.0,0.0], best=[0.0,0.0], current=[0.0,0.0]
            for k in 0..<14400 {
                let old=face.yaw, dt=1.0/24
                face.advance(dt)
                #expect(abs(face.yaw-old)<0.050)
                for i in 0...1 {
                    if (i==0 ? -1.0:1.0)*face.yaw>0.32 {
                        counts[i]+=1; current[i]+=dt; best[i]=max(best[i],current[i]); missing[i]=0
                    } else {current[i]=0;missing[i]+=dt}
                }
                if k>600 {sampleMaxGap=max(sampleMaxGap,missing.max()!)}
            }
            #expect(best.allSatisfy{$0>=3.5})
            let fraction=Double(counts[0])/Double(counts[0]+counts[1])
            extremes[0]=min(extremes[0],fraction);extremes[1]=max(extremes[1],fraction)
        }
        #expect(starts.count==2 && extremes[0]>0.43 && extremes[1]<0.57 && sampleMaxGap<22)
        print("FACING 24 seeds × 600 s idle; share of left side-display time",extremes,"longest gap",sampleMaxGap)
    }

    @Test func fullMotionAtScreenEdgeOffersBothViewsAndRetainsEdgePatrol() {
        let bounds=CGRect(x:0,y:0,width:1110,height:690)
        var least=1.0, greatest=0.0, longest=0.0
        for seed in 0..<12 {
            var m=DesktopMotion(origin:CGPoint(x:1090,y:100),limits:bounds,at:0,seed:UInt64(seed))
            var counts=[0,0], missed=[0.0,0.0], best=[0.0,0.0], run=[0.0,0.0]
            for n in 0..<14400 {
                m.advance(at:Double(n)/24,contactPose:nil)
                let a=m.appearance
                let yaw=a.displayHeading+IdleFacing.authoredYaw+Double.pi/20*a.pose.gaze
                for i in 0...1 {
                    if m.activity == .idle && (i==0 ? -1.0:1.0)*yaw>0.28 {
                        counts[i]+=1;run[i]+=1.0/24;best[i]=max(best[i],run[i]);missed[i]=0
                    } else {run[i]=0;missed[i]+=1.0/24}
                }
                if n>600 {longest=max(longest,missed.max()!)}
            }
            #expect(best.allSatisfy{$0>=3.5})
            let fraction=Double(counts[0])/Double(counts[0]+counts[1])
            least=min(least,fraction);greatest=max(greatest,fraction)
        }
        print("FACING 12 complete desktop simulations × 600 s; share of readable idle views",least,greatest,"longest unavailable gap",longest)
        #expect(least>0.40 && greatest<0.60)
    }

    @Test func freezesDisplayedSideAcrossContactAndResumesWithoutCatchup() {
        let bounds=CGRect(x:0,y:0,width:1000,height:670)
        var motion=DesktopMotion(origin:CGPoint(x:760,y:100),limits:bounds,at:0,seed:42)
        for frame in 0..<690 {motion.advance(at:Double(frame)/60,contactPose:nil)}
        let frozen=motion.appearance.displayHeading, pos=motion.appearance.origin
        _=motion.interrupt()
        for frame in 690..<2000 {
            motion.advance(at:Double(frame)/60,contactPose:.rest)
            #expect(motion.appearance.displayHeading==frozen && motion.appearance.origin==pos)
        }
        motion.advance(at:2000.0/60,contactPose:nil)
        #expect(abs(motion.appearance.displayHeading-frozen)<0.000001)
    }

    @Test @MainActor func realProjectedFishOffersAContiguousNearFinAtBothSizesAndBothRestAngles() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for scale in [.mini as PetDisplayScale, .standard] {
            let size=scale.windowSize
            let scene=try CompactPetScene(size:size,extent:0.44,restingYaw:Float(IdleFacing.authoredYaw),asset:root.appendingPathComponent("model/PufferRuntime.usdz"))
            for angle in [-0.51,-0.38,0.38,0.51] {
                scene.apply(.rest,heading:angle-IdleFacing.authoredYaw,hoverX:0,mouth:.rest)
                let snout=try #require(scene.snoutPoint)
                #expect(scene.hit(snout) == .snout)
                var hits=[PectoralSide:Set<Int>](), maxSquare=[PectoralSide:Int]()
                let strideWidth=Int(size.width)
                for y in 0..<Int(size.height) {for x in 0..<strideWidth {
                    if case let .fin(side)=scene.hit(CGPoint(x:Double(x)+0.5,y:Double(y)+0.5)){hits[side,default:[]].insert(y*strideWidth+x)}
                }}
                for (side,set) in hits {
                    var best=0
                    for p in set {
                        var w=1
                        while (0...w).allSatisfy({j in set.contains(p+w+j*strideWidth) && set.contains(p+w*strideWidth+j)}) {w+=1}
                        best=max(best,w)
                    }
                    maxSquare[side]=best
                }
                let near:PectoralSide=angle>0 ? .left:.right
                print("FACING mesh",scale,angle,"hit samples near",hits[near]?.count ?? 0,"square",maxSquare[near] ?? 0,"points")
                #expect((hits[near]?.count ?? 0)>=16 && (maxSquare[near] ?? 0)>=3)
            }
        }
    }
}
