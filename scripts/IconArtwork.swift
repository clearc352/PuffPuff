import AppKit
import Metal
import SceneKit
import PuffPuffInteraction

// Offline artwork authoring only. The actual bundled mesh, texture, lighting and
// studio camera draw the puffer. Apps load finished, static artwork; no renderer starts for icons.
@main struct IconArtwork {
    enum Failure:Error { case gpu, image, arguments }
    static func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->NSColor {NSColor(srgbRed:r,green:g,blue:b,alpha:a)}
    @MainActor static func main() throws {
        guard CommandLine.arguments.count==3 else {throw Failure.arguments}
        let model=URL(fileURLWithPath:CommandLine.arguments[1]), out=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        guard let gpu=MTLCreateSystemDefaultDevice() else {throw Failure.gpu}
        let portrait = try snapshot(model: model, gpu: gpu, yaw: 0.27, heading: 0.11, opening: 0.16)
        guard let crop = portrait.cgImage(forProposedRect:nil, context:nil, hints:nil) else {throw Failure.image}
        // A transparent size reference, rendered once, never a second scene in Settings.
        let width = 400, height = Int((CGFloat(width) * portrait.size.height / portrait.size.width).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.image }
        context.interpolationQuality = .high
        context.translateBy(x: CGFloat(width), y: 0)
        context.scaleBy(x: -1, y: 1)
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let photo = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: photo).representation(using: .png, properties: [:])
        else { throw Failure.image }
        try png.write(to: out.appendingPathComponent("PuffPuffPortrait.png"))
        let set=out.appendingPathComponent("PuffPuff.iconset",isDirectory:true)
        try FileManager.default.createDirectory(at:set,withIntermediateDirectories:true)
        for points in [16,32,128,256,512] {for multiplier in [1,2] {
            let px=points*multiplier
            let name="icon_\(points)x\(points)"+(multiplier==2 ? "@2x":"")+".png"
            try artwork(portrait,px:px,small:points<=32).write(to:set.appendingPathComponent(name))
        }}
        // A friendlier, close-to-front three-quarter view for the settings header.
        let face = try snapshot(model: model, gpu: gpu, yaw: 0.0, heading: 0.085, opening: 0.30)
        try settingsMascot(face).write(to:out.appendingPathComponent("PuffPuffSettings.png"))
    }
    @MainActor static func artwork(_ fish:NSImage,px:Int,small:Bool)throws->Data {
        guard let space=CGColorSpace(name:CGColorSpace.sRGB),
              let ctx=CGContext(data:nil,width:px,height:px,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw Failure.image}
        NSGraphicsContext.saveGraphicsState();defer{NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
        let s=CGFloat(px)/1024;ctx.scaleBy(x:s,y:s);ctx.interpolationQuality = .high
        let square=CGRect(x:58,y:64,width:908,height:908)
        let tile=NSBezierPath(roundedRect:square,xRadius:205,yRadius:205)
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow();shadow.shadowColor=color(0.01,0.13,0.18,0.28);shadow.shadowOffset = .init(width:0,height:-17);shadow.shadowBlurRadius=24;shadow.set()
        color(0.05,0.32,0.35).setFill();tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState();tile.addClip()
        NSGradient(colors:[color(0.025,0.28,0.34),color(0.075,0.49,0.54),color(0.38,0.73,0.70)])!.draw(in:square,angle:64)
        if !small {
            // Two quiet refracted arcs; keep the water behind the portrait, not across its face.
            for (offset,alpha) in [(0,0.16),(30,0.09)] {
                let a=NSBezierPath();a.move(to:.init(x:48,y:290+offset));a.curve(to:.init(x:977,y:225+offset),controlPoint1:.init(x:400,y:460+offset),controlPoint2:.init(x:598,y:110+offset))
                color(0.69,0.96,0.91,alpha).setStroke();a.lineWidth=4;a.stroke()
            }
            for (x,y,d) in [(223,760,49),(270,818,20)] {
                let box=CGRect(x:x,y:y,width:d,height:d);let bubble=NSBezierPath(ovalIn:box)
                color(0.84,1,0.98,0.065).setFill();bubble.fill();color(0.81,1,0.97,0.49).setStroke();bubble.lineWidth=4;bubble.stroke()
                color(0.95,1,1,0.7).setFill();NSBezierPath(ovalIn:.init(x:x+Int(Double(d)*0.21),y:y+Int(Double(d)*0.61),width:max(3,d/7),height:max(3,d/7))).fill()
            }
        }
        let width:CGFloat=small ? 842:780
        let height=width*fish.size.height/fish.size.width
        let r=CGRect(x:511-width/2,y:509-height/2,width:width,height:height)
        NSGraphicsContext.saveGraphicsState()
        let fishShadow=NSShadow();fishShadow.shadowColor=color(0.02,0.15,0.19,0.28);fishShadow.shadowOffset = .init(width:0,height:-12);fishShadow.shadowBlurRadius=20;fishShadow.set()
        fish.draw(in:r,from:.zero,operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.restoreGraphicsState()
        color(0.74,0.92,0.90,0.52).setStroke();tile.lineWidth=2;tile.stroke()
        guard let cg=ctx.makeImage(),let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else{throw Failure.image}
        return data
    }

    @MainActor private static func snapshot(model: URL, gpu: MTLDevice, yaw: Float, heading: Double,
                                             opening: Double) throws -> NSImage {
        let dims=CGSize(width:480,height:480)
        let fish=try CompactPetScene(size:dims,extent:0.44,restingYaw:yaw,asset:model)
        fish.apply(.rest,heading:heading,hoverX:0,mouth:.init(pout:0,opening:opening,cheeks:0.28))
        let renderer=SCNRenderer(device:gpu,options:nil)
        renderer.scene=fish.view.scene;renderer.pointOfView=fish.view.pointOfView
        let snap=renderer.snapshot(atTime:0,with:.init(width:1700,height:1700),antialiasingMode:.multisampling4X)
        guard let tif=snap.tiffRepresentation,let rep=NSBitmapImageRep(data:tif),let src=rep.cgImage,rep.hasAlpha,rep.samplesPerPixel==4,rep.bitsPerSample==8,let bytes=rep.bitmapData else{throw Failure.image}
        let w=rep.pixelsWide,h=rep.pixelsHigh,c=rep.bitmapFormat.contains(.alphaFirst) ? 0:3
        var x0=w,y0=h,x1=0,y1=0
        for y in 0..<h {for x in 0..<w where bytes[y*rep.bytesPerRow+4*x+c]>8 {x0=min(x0,x);x1=max(x1,x);y0=min(y0,y);y1=max(y1,y)}}
        guard x0>1 && y0>1 && x1<w-2 && y1<h-2 && x1-x0>w/3,
              let crop=src.cropping(to:CGRect(x:x0-2,y:y0-2,width:x1-x0+5,height:y1-y0+5)) else{throw Failure.image}
        let portrait=NSImage(cgImage:crop,size:NSSize(width:crop.width,height:crop.height))
        return portrait
    }

    // Separate from the Finder icon. The fin tips extend beyond a pearl-edged
    // round water lens so that the silhouette stays clear against both themes.
    @MainActor static func settingsMascot(_ face: NSImage, px: Int = 256) throws -> Data {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data:nil, width:px, height:px, bitsPerComponent:8, bytesPerRow:0,
                                      space:space, bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.image }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context, flipped:false)
        let scale = CGFloat(px)/100
        context.scaleBy(x:scale, y:scale)
        context.interpolationQuality = .high
        let lens = NSBezierPath(ovalIn:CGRect(x:4, y:4, width:92, height:92))
        NSGradient(colors: [color(0.10,0.25,0.61), color(0.18,0.59,0.88), color(0.41,0.88,0.92)])?
            .draw(in:lens, angle:66)
        lens.lineWidth = 1.4
        color(0.76,0.95,1,0.88).setStroke()
        lens.stroke()
        for (x,y,r) in [(25.5,80.0,3.5),(33,86,1.8)] {
            color(0.94,1,1,0.94).setFill()
            NSBezierPath(ovalIn:CGRect(x:x-r, y:y-r, width:2*r, height:2*r)).fill()
        }
        let width:CGFloat = 97, height = width * face.size.height / face.size.width
        let shadow = NSShadow()
        shadow.shadowColor = color(0.02,0.07,0.25,0.44)
        shadow.shadowBlurRadius = CGFloat(px) * 0.028
        shadow.shadowOffset = .init(width:0,height:-CGFloat(px)*0.022)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        context.translateBy(x:50, y:48)
        context.rotate(by: -0.10)
        face.draw(in:CGRect(x:-width/2,y:-height/2,width:width,height:height),
                  from:.zero,operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        guard let cg = context.makeImage(),
              let bytes = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
        else { throw Failure.image }
        return bytes
    }
}
