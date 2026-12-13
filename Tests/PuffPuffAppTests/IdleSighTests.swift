import AppKit
import Metal
import SceneKit
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

struct IdleSighTests {
    private func turn(_ s: inout IdleSigh, from t: Double, block: Bool = false, reduce: Bool = false) {
        _ = s.sample(at: t, activity: .idle, free: true)
        for i in 1...20 {
            _ = s.sample(at: t + Double(i)/4, activity: .turn, free: !(block && i == 10))
        }
        _ = s.sample(at: t+5.25, activity: .idle, free: true, reduceMotion: reduce)
    }

    @Test func noDeferredBreathAfterContactSleepOrInterruptedTurn() {
        var s = IdleSigh(seed: 100)
        turn(&s, from: 0, block: true)
        #expect(!s.isPlaying)
        turn(&s, from: 10, reduce: true)
        #expect(!s.isPlaying)
        _ = s.sample(at: 20, activity: .idle, free: true)
        _ = s.sample(at: 20.1, activity: .turn, free: true)
        _ = s.sample(at: 25, activity: .idle, free: true)
        #expect(!s.isPlaying)
        turn(&s, from: 30)
        #expect(s.isPlaying)
        _ = s.sample(at: 35.45, activity: .idle, free: true)
        _ = s.sample(at: 35.65, activity: .idle, free: true)
        _ = s.sample(at: 35.85, activity: .idle, free: true)
        _ = s.sample(at: 36.05, activity: .idle, free: true)
        let last = s.sample(at: 36.25, activity: .idle, free: true)
        let interrupted = s.sample(at: 36.26, activity: .contact, free: false)
        #expect(last == interrupted && last.tuck == 1)
        let a = s.sample(at: 36.48, activity: .idle, free: true)
        var pose = PetPose.rest, lips = MouthPose.rest, body = ExhaleBodyFrame.neutral
        a.apply(pose: &pose, mouth: &lips, body: &body)
        #expect(body.axes.y > 0.8 && body.axes.y < 0.95)
        #expect(s.sample(at: 36.73, activity: .idle, free: true) == .init())
        #expect(!s.isPlaying)
        turn(&s, from: 40)
        s.reset()
        #expect(!s.isPlaying)
    }

    @Test func isolatedClockDoesNotChangeThePatrolAndOnlyFollowsSomeDances() {
        let rect = CGRect(x: 0, y: 0, width: 1000, height: 740)
        var count = 0, danced = 0
        for seed in UInt64(0)..<8 {
            var m = DesktopMotion(origin: .zero, limits: rect, at: 0, seed: seed)
            var s = IdleSigh(seed: seed)
            for i in 0...14400 {
                let t = Double(i)/24
                let before = m.activity
                m.advance(at:t,contactPose:nil)
                let active = s.isPlaying, sample = m.appearance
                _ = s.sample(at: t, activity: m.activity, free: true)
                if before == .turn && m.activity == .idle { danced += 1 }
                if !active && s.isPlaying {
                    count += 1
                    #expect(before == .turn && m.activity == .idle && sample == m.appearance)
                }
            }
        }
        #expect(count > 20 && count < danced - 8)
        print("SIGH eligible: \(count)/\(danced) across 8 × 10 min")
    }

    @Test func breathingReturnsExactlyAndTheChoreographyIsFrameContinuous() {
        let base = PetPose(lean: 0.05, finDeflection: 0.07, breathing: 0.43)
        var old = ExhaleBodyFrame.neutral
        var maxStep: Float = 0
        for n in 0...180 {
            let t = Double(n)/60
            var pose = base, lips = MouthPose.rest, body = ExhaleBodyFrame.neutral
            IdleSigh.Frame.at(t).apply(pose:&pose, mouth:&lips, body:&body)
            maxStep = max(maxStep, abs(body.axes.y-old.axes.y))
            old = body
            #expect(pose.breathing == base.breathing && pose.lean == base.lean)
            if n == 30 { #expect(lips.opening > 0.93) }
            if n == 60 { #expect(body.axes.y < 0.8 && body.axes.x > 0.83 && pose.finDeflection < -0.55) }
            if n == 100 { #expect(pose.finDeflection > 0.40 && lips == .rest) }
            if n == 0 || t >= IdleSigh.duration { #expect(pose == base && lips == .rest && body == .neutral) }
        }
        #expect(maxStep < 0.013)
        print("SIGH max change in y scaling at 60 Hz", maxStep)
    }

    @Test @MainActor func renderedFaceAndProfileStayInsideThePanelAndRetainVisibleHits() throws {
        guard let path = ProcessInfo.processInfo.environment["PUFF_SIGH_QA"] else { return }
        let b = URL(fileURLWithPath:path,isDirectory:true)
        let gpu = try #require(MTLCreateSystemDefaultDevice())
        let model = b.appendingPathComponent("source/model/PufferRuntime.usdz")
        for scale in [PetDisplayScale.mini, .standard] {
            let size = scale.windowSize
            let scene = try CompactPetScene(size:size,extent:0.44,restingYaw:.pi/15,asset:model)
            let renderer = SCNRenderer(device:gpu,options:nil)
            renderer.scene = scene.view.scene
            renderer.pointOfView = scene.view.pointOfView
            for (name, yaw) in [("front",0.0), ("left",-0.46), ("right",0.46), ("side",Double.pi/2)] {
                var normal = 0
                var first = Data()
                for (label, t) in [("rest",0.0),("gather",0.25),("puff",0.52),("sink",0.76),
                                   ("tuck",1.10),("open",1.35),("paddle",1.72),("float",2.27),("end",2.65)] {
                    var pose = PetPose.rest, lips = MouthPose.rest, body = ExhaleBodyFrame.neutral
                    IdleSigh.Frame.at(t).apply(pose:&pose,mouth:&lips,body:&body)
                    scene.apply(pose,heading:yaw-IdleFacing.authoredYaw,hoverX:0,mouth:lips,exhale:body)
                    let image = renderer.snapshot(atTime:0,with:.init(width:size.width*2,height:size.height*2),antialiasingMode:.multisampling4X)
                    let tif = try #require(image.tiffRepresentation)
                    let rep = try #require(NSBitmapImageRep(data:tif))
                    let pixels = try #require(rep.bitmapData)
                    let channel = rep.bitmapFormat.contains(.alphaFirst) ? 0 : 3
                    let w = rep.pixelsWide, h = rep.pixelsHigh
                    var count = 0, xmin = w, ymin = h, xmax = 0, ymax = 0
                    for y in 0..<h {
                        for x in 0..<w where pixels[y*rep.bytesPerRow+4*x+channel] > 32 {
                            count += 1
                            xmin = min(xmin,x); xmax = max(xmax,x); ymin = min(ymin,y); ymax = max(ymax,y)
                        }
                    }
                    #expect(min(xmin, ymin, w-xmax, h-ymax) > 3 && count > 1000)
                    if name != "side" {
                        var hits = 0, visible = 0
                        for y in stride(from:2,to:Int(size.height)-1,by:3) {
                            for x in stride(from:2,to:Int(size.width)-1,by:3) {
                                let p = CGPoint(x:x,y:y)
                                if scene.hit(p).belly != nil {
                                    hits += 1
                                    let row = scene.view.isFlipped ? y*2:h-1-y*2
                                    if pixels[row*rep.bytesPerRow+x*8+channel] > 32 { visible += 1 }
                                }
                            }
                        }
                        #expect(hits > 8 && Double(visible) / Double(max(1,hits)) > 0.98)
                        let nose = try #require(scene.snoutPoint)
                        #expect(scene.hit(nose) == .snout)
                    }
                    let data = try #require(rep.representation(using:.png,properties:[:]))
                    if label == "rest" { normal = count; first = data }
                    if label == "end" { #expect(first == data) }
                    let ratio = Double(count)/Double(max(1,normal))
                    if label == "tuck" { #expect((0.54...0.85).contains(ratio)) }
                    let filename = "\(scale.rawValue)-\(name)-\(label).png"
                    try data.write(to:b.appendingPathComponent("qa/"+filename))
                    print("SIGH frame", filename, xmax-xmin+1, ymax-ymin+1, "area",ratio)
                }
            }
        }
    }
}
