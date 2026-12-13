import AppKit

/// A front view of PufferRuntime reduced to its strongest contours: two little
/// fins, three soft spines, wide glossy eyes and the short open-mouth smile.
/// A template has no backdrop: AppKit owns ink, vibrancy and menu highlights.
@MainActor enum PufferMenuMark {
    static func configure(_ button: NSStatusBarButton) {
        button.toolTip = "PuffPuff"
        button.setAccessibilityLabel("PuffPuff")
        button.setAccessibilityIdentifier("PuffPuff.StatusItem")
        guard let image = image() else {
            button.title = "PuffPuff"
            return
        }
        button.title = ""
        button.image = image
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
    }

    static func image() -> NSImage? {
        template(width:20, height:18) { scale in
            let fish = NSBezierPath()
            fish.windingRule = .evenOdd
            fish.move(to: .init(x:10, y:17))
            func arc(_ x:CGFloat, _ y:CGFloat, _ a:CGFloat, _ b:CGFloat, _ c:CGFloat, _ d:CGFloat) {
                fish.curve(to:.init(x:x,y:y), controlPoint1:.init(x:a,y:b), controlPoint2:.init(x:c,y:d))
            }
            arc(3,13, 6.9,17, 4.45,15.8)
            arc(2.2,9, -0.35,13.45, -0.05,8.25)
            arc(5.3,3.6, 2.4,6.65, 3.55,4.95)
            arc(8.2,2.3, 5.1,1.7, 5.68,1.32)
            arc(11.8,2.3, 9.82,0.02, 10.18,0.02)
            arc(14.7,3.6, 14.32,1.32, 14.9,1.7)
            arc(17.8,9, 16.45,4.95, 17.6,6.65)
            arc(17,13, 20.05,8.25, 20.35,13.45)
            arc(10,17, 15.55,15.8, 13.1,17)
            fish.close()
            for x:CGFloat in [6,14] {
                fish.appendOval(in:CGRect(x:x-1.72, y:6, width:3.44, height:4.1))
                // Tiny glints work at 2×; leave a clean aperture on 1× displays.
                if scale == 2 {
                    fish.appendOval(in:CGRect(x:x-0.95, y:6.67, width:1.2, height:1.2))
                }
            }
            fish.move(to:.init(x:8, y:10.25))
            arc(12,10.25, 9.3,10.6, 10.7,10.6)
            arc(8,10.25, 11.75,14.1, 8.25,14.1)
            fish.close()
            NSColor.black.setFill()
            fish.fill()
        }
    }

    /// Bake tiny marks once at native scale. No per-frame or appearance work.
    static func template(width:Int, height:Int, draw:(Int) -> Void) -> NSImage? {
        let size = NSSize(width:width, height:height)
        let image = NSImage(size:size)
        for scale in [1,2] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width*scale,
                pixelsHigh:height*scale, bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
                colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0),
                let context = NSGraphicsContext(bitmapImageRep:rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            let cg = context.cgContext
            cg.clear(CGRect(x:0,y:0,width:width*scale,height:height*scale))
            cg.translateBy(x:0, y:CGFloat(height*scale))
            cg.scaleBy(x:CGFloat(scale), y:-CGFloat(scale))
            draw(scale)
            NSGraphicsContext.restoreGraphicsState()
            rep.size = size
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        image.accessibilityDescription = "PuffPuff"
        return image
    }
}

