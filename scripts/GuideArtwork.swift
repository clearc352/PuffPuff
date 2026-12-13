// Build from the source root alongside the release or debug Interaction module:
// o=path/to/out/Products/Debug
// xcrun swiftc -O -target arm64-apple-macosx15.0 -swift-version 6 -package-name source -module-name GuideArt -parse-as-library -I "$o" "$o/PuffPuffInteraction.o" Sources/PuffPuffApp/*.swift scripts/GuideArtwork.swift -o .build/GuideArtwork
// .build/GuideArtwork "$PWD"
import AppKit
import SceneKit
import Metal
import AVFoundation
import PuffPuffInteraction

/// Offline synthetic gestures. The app only decodes the transparent result;
/// playback cannot see or affect live state, cooldowns, haptics, or the trackpad.
@MainActor @main struct GuideArtwork {
    typealias G = GuideStoryboard
    static let w = G.tileWidth, h = G.tileHeight
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let format = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    enum Failure: Error { case gpu, render, tap, timeline, movie }

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let base = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = base.appendingPathComponent("artwork")
        guard let gpu = MTLCreateSystemDefaultDevice(),
              let sheet = CGContext(data:nil,width:w*G.columns,height:h*G.rows,bitsPerComponent:8,
                                    bytesPerRow:0,space:rgb,bitmapInfo:format) else { throw Failure.gpu }
        sheet.clear(.init(x:0, y:0, width:w*G.columns, height:h*G.rows))
        let scene = try CompactPetScene(size:.init(width:300,height:260),extent:0.44,restingYaw:.pi/15,
                                       asset:base.appendingPathComponent("model/PufferRuntime.usdz"))
        let renderer=SCNRenderer(device:gpu,options:nil)
        renderer.scene=scene.view.scene
        renderer.pointOfView=scene.view.pointOfView
        scene.apply(.rest,heading:0.09,hoverX:0,mouth:.rest)
        var pivot: SIMD3<Float>?
        let hit = scene.hit(.init(x:150,y:scene.view.isFlipped ? 172:88),bellyPoint:&pivot)
        guard BellyCheekPatch.horizontal(hit,pivot) != nil, let pivot else { throw Failure.tap }
        renderer.pointOfView?.camera?.fieldOfView = 68
        for route in G.Route.allCases {
            sheet.clear(.init(x:0,y:0,width:w*G.columns,height:h*G.rows))
            try render(route, scene:scene, renderer:renderer, pivot:pivot, sheet:sheet, output:output)
            guard let picture = sheet.makeImage(),
                  let png = NSBitmapImageRep(cgImage:picture).representation(using:.png,properties:[:]) else { throw Failure.render }
            try png.write(to:output.appendingPathComponent(route.posterResource+".png"),options:.atomic)
        }
    }

    static func render(_ route:G.Route, scene:CompactPetScene, renderer:SCNRenderer, pivot:SIMD3<Float>,
                       sheet:CGContext, output:URL) throws {
        let dst = output.appendingPathComponent(route.resource+".mov")
        let tmp = output.appendingPathComponent(".\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL:tmp, fileType:.mov)
        let options:[String:Any] = [AVVideoCodecKey:AVVideoCodecType.hevcWithAlpha,
            AVVideoWidthKey:w, AVVideoHeightKey:h, AVVideoCompressionPropertiesKey:[
                AVVideoAverageBitRateKey:3_000_000, AVVideoExpectedSourceFrameRateKey:60,
                AVVideoMaxKeyFrameIntervalKey:60, AVVideoAllowFrameReorderingKey:false]]
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:options)
        let pipe = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:w, kCVPixelBufferHeightKey as String:h,
            kCVPixelBufferCGImageCompatibilityKey as String:true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.movie }
        writer.startSession(atSourceTime:.zero)
        let head = route == .forehead
        var rub=BellyTickleSession(revealOnLift:true), squeeze=BellySquishSession()
        var brow=HeadPettingSession(crescendo:true,revealOnLift:true,selectEgg:{.backflip})
        let badge=RubBubbleArt(frame:.init(origin:.zero,size:PetRubBubble.size))
        var lastBadge = -1, minMargin = Int.max
        for i in 0..<route.count {
            try autoreleasepool {
                let t=Double(i)/G.fps
                let down=i<route.releaseFrame
                let u = -cos(t * Double.pi / (head ? 0.70:1.12))
                let sample=TouchSnapshot(uptime:t,contact:.init(identity:1,x:0.5+(head ? 0.075:0.13)*u,y:0.5))
                let release=TouchSnapshot(uptime:t,end:.released)
                var cue:RubBubbleCue?
                if head {
                    if down {
                        brow.consume(sample,headHit:u*0.12,allowsFeedback:false)
                    } else if i == route.releaseFrame {
                        guard brow.presentation.pending else {throw Failure.timeline}
                        brow.consume(release,headHit:nil,allowsFeedback:false,verifiedLift:true)
                        guard brow.presentation.beganAt == t else {throw Failure.timeline}
                    }
                    var pose=brow.advance(at:t)
                    var body = ExhaleBodyFrame.neutral
                    if down {
                        let feedback=brow.rubFeedback(at:t)
                        cue = brow.presentation.pending ? .earnedHeart(feedback.phase) :
                            .make(feedback.phase,fraction:feedback.fraction,remaining:0,celebrating:false,armed:true)
                        pose=HeadMoodCues.affectionate(base:pose,seconds:brow.qualifyingSeconds)
                    } else if let release=brow.presentation.beganAt {
                        let age=t-release
                        let variant=HeadEggVariant.backflip
                        body=variant.body(at:age)
                        pose=variant.face(base:body.pose(base:pose),elapsed:age)
                    }
                    scene.apply(pose,heading:0.09,hoverX:0,mouth:.rest,exhale:body)
                } else {
                    if i<=route.releaseFrame {
                        let s=down ? sample:release
                        squeeze.consume(s,isVisibleBelly:true,surfacePoint:SIMD3<Double>(pivot))
                        rub.consume(s,verifiedRaw:true,surface:pivot)
                        if down {
                            cue = .belly(BellyTickleSession.comfortStage(seconds:rub.seconds,turns:rub.turns))
                        } else {
                            guard (rub.presentation.beganAt == t) == (route == .keepRubbing) else {throw Failure.timeline}
                        }
                    }
                    let p=rub.frame(at:t), press=squeeze.pose(at:t)
                    var mouth=BellySquishSurface.mouth(press,over:.rest)
                    mouth.opening=max(mouth.opening,p.open)
                    scene.apply(p.face(press.blending(into:.rest)),heading:0.09,hoverX:0,mouth:mouth,
                                exhale:p.body(.neutral),play:.init(belly:press,tickle:p))
                }
                if let cue, cue.ticks != lastBadge {
                    lastBadge=cue.ticks
                    print(route,"frame",i,"cue",cue.kind,lastBadge)
                }
                let picture=renderer.snapshot(atTime:t,with:.init(width:900,height:780),antialiasingMode:.multisampling4X)
                guard let cg=picture.cgImage(forProposedRect:nil,context:nil,hints:nil) else {throw Failure.render}
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed {throw writer.error ?? Failure.movie}
                    Thread.sleep(forTimeInterval:0.002)
                }
                var buffer:CVPixelBuffer?
                guard let pool=pipe.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer)==kCVReturnSuccess,
                      let pixel=buffer else {throw Failure.movie}
                CVPixelBufferLockBaseAddress(pixel,[])
                let row=CVPixelBufferGetBytesPerRow(pixel)
                guard let p=CVPixelBufferGetBaseAddress(pixel),
                      let c=CGContext(data:p,width:w,height:h,bitsPerComponent:8,bytesPerRow:row,space:rgb,bitmapInfo:format)
                else {throw Failure.render}
                c.clear(.init(x:0,y:0,width:w,height:h))
                c.interpolationQuality = .high
                c.draw(cg,in:.init(x:120,y:8,width:480,height:416))
                // Check the source render edge *before* compositing badges.
                let data=p.assumingMemoryBound(to:UInt8.self)
                for y in 8..<(h-8) {
                    let margin=min(y-8,h-9-y)
                    if margin >= minMargin {continue}
                    for x in 120..<(w-120) where data[y*row+x*4+3] > 32 {
                        minMargin=margin;break
                    }
                }
                guard minMargin>0 else {print("edge",i);throw Failure.render}
                drawContact(c, head:head, cue:cue, badge:badge, t:t, move:u)
                if let k=route.keyframes.firstIndex(of:i) {
                    let tile=k
                    sheet.draw(c.makeImage()!,in:.init(x:tile%G.columns*w,y:(G.rows-1-tile/G.columns)*h,width:w,height:h))
                }
                CVPixelBufferUnlockBaseAddress(pixel,[])
                guard pipe.append(pixel,withPresentationTime:.init(value:Int64(i),timescale:60)) else {throw writer.error ?? Failure.movie}
            }
        }
        writer.endSession(atSourceTime:.init(value:Int64(route.count),timescale:60))
        input.markAsFinished()
        let done=DispatchSemaphore(value:0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {throw writer.error ?? Failure.movie}
        if FileManager.default.fileExists(atPath:dst.path) {
            _ = try FileManager.default.replaceItemAt(dst,withItemAt:tmp)
        } else {try FileManager.default.moveItem(at:tmp,to:dst)}
        print("OK",route,route.count,"frames, minimum source margin",minMargin)
    }

    static func drawContact(_ c:CGContext, head:Bool, cue:RubBubbleCue?, badge:RubBubbleArt, t:Double, move:Double) {
        guard let cue else {return}
        c.saveGState()
        c.scaleBy(x:2,y:2)
        let y=head ? 146.0:79.0
        let x=180+move*16
        let tint=SettingsInk.color(0xD02A62)
        c.setLineCap(.round)
        c.setStrokeColor(tint.withAlphaComponent(0.5).cgColor)
        c.setLineWidth(2.5)
        c.move(to:.init(x:164,y:y)); c.addLine(to:.init(x:196,y:y)); c.strokePath()
        for (r,color) in [(12+sin(t*6),tint.withAlphaComponent(0.22)),(7.0,NSColor.white),(4.7,tint)] {
            c.setFillColor(color.cgColor)
            c.fillEllipse(in:.init(x:x-r,y:y-r,width:r*2,height:r*2))
        }
        c.translateBy(x:head ? 55:255,y:head ? 149:55)
        c.scaleBy(x:1.42,y:1.42)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:false)
        badge.cue=cue;badge.tail=head ? .right:.left
        NSAppearance(named:.aqua)!.performAsCurrentDrawingAppearance {badge.draw(badge.bounds)}
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
    }
}
