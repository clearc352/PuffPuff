import AppKit
import Metal
import SceneKit
import Testing
@testable import PuffPuffApp
import PuffPuffInteraction

struct BellyTickleRenderTests {
    @Test @MainActor func fourScalesBothSidesKeepTheBloatedBellyInsideThePanel() throws {
        guard let path=ProcessInfo.processInfo.environment["PUFF_TICKLE_QA"] else{return}
        let b=URL(fileURLWithPath:path,isDirectory:true), model=b.appendingPathComponent("source/model/PufferRuntime.usdz")
        let gpu=try #require(MTLCreateSystemDefaultDevice())
        for scale in PetDisplayScale.allCases {
            let dims=scale.windowSize, sc=try CompactPetScene(size:dims,extent:0.44,restingYaw:.pi/15,asset:model)
            let renderer=SCNRenderer(device:gpu,options:nil);renderer.scene=sc.view.scene;renderer.pointOfView=sc.view.pointOfView
            for dir in [-1.0,1.0] {
                sc.apply(.rest,heading:dir*0.39,hoverX:0,mouth:.rest)
                var bellyPoints=[CGPoint]()
                for y in stride(from:4,to:Int(dims.height)-4,by:3) {for x in stride(from:4,to:Int(dims.width)-4,by:3) {
                    let q=CGPoint(x:x,y:y);var xyz:SIMD3<Float>?
                    let hit=sc.hit(q,bellyPoint:&xyz)
                    if hit.belly != nil {bellyPoints.append(q)}
                }}
                func median(_ points:[CGPoint])->CGPoint? {
                    guard !points.isEmpty else{return nil}
                    let x=points.map(\.x).reduce(0,+)/CGFloat(points.count),y=points.map(\.y).reduce(0,+)/CGFloat(points.count)
                    return points.min{hypot($0.x-x,$0.y-y)<hypot($1.x-x,$1.y-y)}
                }
                let fixed=try #require(median(bellyPoints)); var pivot:SIMD3<Float>?
                _=sc.hit(fixed,bellyPoint:&pivot)
                var s=BellyTickleSession()
                var bloomTime:Double?, poses:[(String,BellyTickleFrame)]=[("upright",.rest)]
                var phases=[("offer",0.44),("inflate",0.88),("round",1.35)]
                for i in 0...400 {
                    let t=Double(i)/75
                    _=s.consume(.init(uptime:t,contact:.init(identity:12,x:0.5+dir*0.03*sin(t*8),y:0.50)),verifiedRaw:true,surface:pivot)
                    if BellyTickleSession.comfortStage(seconds:s.seconds,turns:s.turns)==3 {bloomTime=bloomTime ?? t}
                    if let b=bloomTime,let next=phases.first,t-b>=next.1 {
                        poses.append((next.0,s.frame(at:t)));phases.removeFirst()
                        if next.0=="round" {
                            var lifted=s
                            lifted.consume(.init(uptime:t,end:.released),verifiedRaw:false)
                            for (label,dt) in [("short-breathe",0.25),("short-paddle",0.55),("short-float",0.83),("short-right",0.97),("short-end",1.16)] {
                                let f=lifted.frame(at:t+dt)
                                #expect(!f.isRevealing && lifted.awardTime==nil)
                                poses.append((label,f))
                            }
                        }
                    }
                }
                #expect(phases.isEmpty)
                let t=try #require(s.awardTime)
                var prev = Data()
                for (phase,dt) in [("continue",0.0),("float",0.85),("grin",1.11),("hold",1.69),("exhale",2.25),("paddle",2.55),("blink",2.8),("idleBlend",3.20),("rebound",3.45),("settled",3.74)] {poses.append((phase,s.frame(at:t+dt)))}
                var uprightPixels=0, offeredPixels=0
                for (phase,f) in poses {
                    sc.apply(f.face(.rest),heading:dir*0.39,hoverX:0,mouth:.init(pout:0,opening:f.open,cheeks:0),exhale:f.body(.neutral),play:.init(tickle:f))
                    if ["offer","inflate","round","continue"].contains(phase) {
                        var xyz:SIMD3<Float>?;let h=sc.hit(fixed,bellyPoint:&xyz)
                        #expect(BellyCheekPatch.horizontal(h,xyz) != nil)
                    }
                    let img=renderer.snapshot(atTime:0,with:CGSize(width:2*dims.width,height:2*dims.height),antialiasingMode:.multisampling4X)
                    let tif=try #require(img.tiffRepresentation), rep=try #require(NSBitmapImageRep(data:tif))
                    let bytes=try #require(rep.bitmapData)
                    #expect(rep.hasAlpha && rep.samplesPerPixel==4 && rep.bitsPerSample==8)
                    let ch=rep.bitmapFormat.contains(.alphaFirst) ? 0:3
                    var count=0, xmin=rep.pixelsWide,ymin=rep.pixelsHigh,xmax=0,ymax=0
                    for y in 0..<rep.pixelsHigh {for x in 0..<rep.pixelsWide where bytes[y*rep.bytesPerRow+4*x+ch]>32 {
                        count+=1;xmin=min(x,xmin);xmax=max(x,xmax);ymin=min(y,ymin);ymax=max(y,ymax)
                    }}
                    #expect(xmin>=2 && ymin>=2 && xmax<rep.pixelsWide-2 && ymax<rep.pixelsHigh-2 && xmax>xmin+20)
                    if phase=="upright" {uprightPixels=count}
                    if phase=="offer" {offeredPixels=count}
                    if phase=="round" {#expect(count>Int(Double(offeredPixels)*1.13) && count>Int(Double(uprightPixels)*1.15))}
                    let data=try #require(rep.representation(using:.png,properties:[:]))
                    #expect(data != prev);prev=data
                    try data.write(to:b.appendingPathComponent("qa/\(scale.rawValue)-\(dir < 0 ? "L":"R")-\(phase).png"))
                    print("TICKLE",scale.rawValue,dir,phase,xmin,ymin,xmax,ymax,"opaque",count)
                }
            }
        }
    }
}

extension BellyTickleRenderTests {
    @Test func framingMovesOnlyTheOverflowingAxisAndUsesDepthOnlyForOpposingEdges() {
        let face = PickTriangle(a: 0, b: 1, c: 2, belly: true)
        func adjustment(_ points: [SIMD3<Float>]) -> SIMD3<Float> {
            let picker = CompactPetPicker(vertices: points, faces: [face])
            return picker.bellyAdjustment(modelToWorld: matrix_identity_float4x4, cameraZ: 1,
                                          slopes: [0.6, 0.5], fins: .neutral, slack: 0)
        }
        #expect(adjustment([[-0.2, 0, 0], [0.1, 0.2, 0], [0, -0.2, 0]]) == .zero)
        // A near vertex needs extra room even when it lies inside the old flat bounds.
        let nudge = adjustment([[-0.2, 0, 0], [0.1, 0.2, 0], [0, -0.4, 0.4]])
        #expect(abs(nudge.y - 0.1) < 0.00001 && nudge.x == 0 && nudge.z == 0)
        let fit = adjustment([[0, -0.8, 0], [-0.2, 0.6, 0], [0.2, 0.6, 0]])
        #expect(abs(fit.y - 0.1) < 0.00001 && abs(fit.z + 0.4) < 0.00001 && fit.x == 0)
    }

    /// Exercise the swipe *against* the facing direction. Centered pivots moving
    /// with the heading alone never exposed the straight cut early in the flip.
    @Test @MainActor func oppositeStrokeFitsAnOffAxisGripBeforeAndAfterLift() throws {
        guard let path = ProcessInfo.processInfo.environment["PUFF_TICKLE_QA"] else { return }
        let model = URL(fileURLWithPath: path).appendingPathComponent("source/model/PufferRuntime.usdz")
        let gpu = try #require(MTLCreateSystemDefaultDevice())
        for scale in PetDisplayScale.allCases {
            let size = scale.windowSize
            let sc = try CompactPetScene(size: size, extent: 0.44, restingYaw: .pi/15, asset: model)
            let renderer = SCNRenderer(device: gpu, options: nil)
            renderer.scene = sc.view.scene
            renderer.pointOfView = sc.view.pointOfView
            for (yaw, x, stroke) in [(-0.642, 120.0, 1.0), (0.213, 165.0, -1.0)] {
                sc.apply(.rest, heading: yaw, hoverX: 0, mouth: .rest)
                let grip = CGPoint(x: size.width * x/300, y: size.height * 70/260)
                var pivot: SIMD3<Float>?
                let region = sc.hit(grip, bellyPoint: &pivot)
                #expect(BellyCheekPatch.horizontal(region, pivot) != nil)
                let anchor = try #require(pivot)
                var session = BellyTickleSession(revealOnLift: true)
                for i in 0...235 {
                    let t = Double(i)/60
                    session.consume(.init(uptime: t, contact: .init(identity: 1, x: 0.5 + stroke*0.03*sin(8*t), y: 0.5)),
                                    verifiedRaw: true, surface: anchor)
                }
                #expect(session.presentation.pending)
                let held = session.frame(at: 235/60.0)
                session.consume(.init(uptime: 236/60.0, end: .released), verifiedRaw: true)
                for f in [held, session.frame(at: 255/60.0), session.frame(at: 265/60.0)] {
                    sc.apply(f.face(.rest), heading: yaw, hoverX: 0, mouth: .init(pout: 0, opening: f.open, cheeks: 0),
                             exhale: f.body(.neutral), play: .init(tickle: f))
                    if !f.isRevealing {
                        var point: SIMD3<Float>?
                        let hit = sc.hit(grip, bellyPoint: &point)
                        #expect(BellyCheekPatch.horizontal(hit, point) != nil)
                    }
                    let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
                    let tiff = try #require(image.tiffRepresentation)
                    let rep = try #require(NSBitmapImageRep(data: tiff))
                    let pixels = try #require(rep.bitmapData)
                    let ch = rep.bitmapFormat.contains(.alphaFirst) ? 0 : 3
                    var top = rep.pixelsHigh, bottom = -1
                    for y in 0..<rep.pixelsHigh {
                        if (0..<rep.pixelsWide).contains(where: { pixels[y*rep.bytesPerRow + 4*$0 + ch] > 8 }) {
                            top = min(top, y)
                            bottom = y
                        }
                    }
                    #expect(top > 0 && bottom < rep.pixelsHigh - 1 && bottom - top > rep.pixelsHigh/2)
                }
            }
        }
    }
}
