import AppKit
import CoreGraphics

/// Neither screenshots, accessibility nor global event monitors are used. The native
/// receiver below this click-through render window should also be the receiver above it,
/// except for our own small aperture. Coordinates are global AppKit logical points.
@MainActor
enum PetWindowOwnership {
    private static var verifiedDockPID:Int32?
    static func matches(top:Int, under:Int, grip:Int?, beneathGrip:Int?)->Bool {
        guard under>=0,top>=0 else{return false}
        if let grip,top==grip {return under==beneathGrip}
        return top==under
    }
    enum Rejection: String { case offWindow, nativeReceiver, screenList, aboveRenderer, unconfirmedFrame }
    enum Route {
        case visible(CGRect)
        case blocked(Rejection)
        var frame: CGRect? { if case .visible(let frame)=self {return frame};return nil }
    }
    static func frameAgrees(_ a:CGRect,_ b:CGRect)->Bool {
        abs(a.minX-b.minX)<=1.5 && abs(a.minY-b.minY)<=1.5 &&
        abs(a.width-b.width)<=1.5 && abs(a.height-b.height)<=1.5
    }
    private static func obstructs(_ row:[String:Any],rect:CGRect,main:NSScreen)->Bool {
        if (row[kCGWindowAlpha as String] as? Double)==0{return false}
        let layer=row[kCGWindowLayer as String] as? Int ?? 0
        if layer==Int(CGWindowLevelForKey(.dockWindow)),let pid=row[kCGWindowOwnerPID as String] as? Int32,
           NSScreen.screens.contains(where:{let f=$0.frame;return rect==CGRect(x:f.minX,y:main.frame.maxY-f.maxY,width:f.width,height:f.height)}){
            if verifiedDockPID==pid {return false}
            if NSRunningApplication(processIdentifier:pid)?.bundleIdentifier=="com.apple.dock"{verifiedDockPID=pid;return false}
        }
        return layer<=Int(CGWindowLevelForKey(.screenSaverWindow))
    }
    /// The same conservative ownership list, only for launch, recovery and autonomous trip planning.
    /// Never read window pixels/titles or accept input based on these rectangles.
    static func recoveryObstacles(render:NSWindow,grip:NSWindow?)->[CGRect]? {
        guard let main=NSScreen.screens.first, render.isVisible,render.windowNumber>0,
            let rows=CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow,.optionIncludingWindow,.excludeDesktopElements],CGWindowID(render.windowNumber)) as? [[String:Any]] else{return nil}
        var out:[CGRect]=[]
        for row in rows {
            guard let id=row[kCGWindowNumber as String] as? Int,let raw=row[kCGWindowBounds as String] as? [String:Any],
                  let box=CGRect(dictionaryRepresentation:raw as CFDictionary) else{return nil}
            if id==render.windowNumber{return out}
            if let grip,id==grip.windowNumber {continue}
            if obstructs(row,rect:box,main:main){out.append(CGRect(x:box.minX,y:main.frame.maxY-box.maxY,width:box.width,height:box.height))}
        }
        return nil
    }
    static func visible(_ point:CGPoint,render:NSWindow,grip:NSWindow?) -> Bool {
        route(point,render:render,grip:grip).frame != nil
    }
    static func route(_ point:CGPoint,render:NSWindow,grip:NSWindow?,recentFrames:[CGRect]=[]) -> Route {
        guard render.isVisible,render.windowNumber>0,
            (render.frame.contains(point) || recentFrames.contains(where:{$0.contains(point)})),
            NSScreen.screens.contains(where:{$0.frame.contains(point)}) else{return .blocked(.offWindow)}
        let top=NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0)
        let under=NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:render.windowNumber)
        let gripID=grip.flatMap{$0.windowNumber>0 ? $0.windowNumber:nil}
        let beneathGrip=gripID.flatMap{top==$0 ? NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:$0):nil}
        guard matches(top:top,under:under,grip:gripID,beneathGrip:beneathGrip) else{return .blocked(.nativeReceiver)}
        // Public point lookup skips ignoresMouseEvents overlays. Look at *only* geometry
        // above the renderer as a conservative visual veto; do not retrieve images or titles.
        // When there is no native receiver (desktop), the render record still proves the point.
        guard let main=NSScreen.screens.first,
              let info=CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow,.optionIncludingWindow,.excludeDesktopElements],CGWindowID(render.windowNumber)) as? [[String:Any]] else{return .blocked(.screenList)}
        let q=CGPoint(x:point.x,y:main.frame.maxY-point.y)
        for row in info {
            guard let id=row[kCGWindowNumber as String] as? Int,
                let bounds=row[kCGWindowBounds as String] as? [String:Any],let rect=CGRect(dictionaryRepresentation:bounds as CFDictionary) else{return .blocked(.screenList)}
            if id==render.windowNumber {
                let shown=CGRect(x:rect.minX,y:main.frame.maxY-rect.maxY,width:rect.width,height:rect.height)
                // Space transitions and Mission Control can project a thumbnail instead of this
                // desktop frame. Do not acquire against stale full-size model coordinates.
                let f=render.frame
                guard rect.contains(q) else{return .blocked(.offWindow)}
                // AppKit publishes our new origin before WindowServer presents the move.
                // Accept only recent origins PuffPuff actually requested, never arbitrary
                // offsets, thumbnails, or windows in a different Space.
                let compatible = recentFrames.contains {
                    abs($0.width-f.width)<=1.5 && abs($0.height-f.height)<=1.5 &&
                    abs(shown.minX-f.minX)<=12 && abs(shown.minY-f.minY)<=12 && frameAgrees(shown,$0)
                }
                guard frameAgrees(shown,f) || compatible else{return .blocked(.unconfirmedFrame)}
                return .visible(shown)
            }
            if id==gripID || !rect.contains(q) {continue}
            if obstructs(row,rect:rect,main:main) {return .blocked(.aboveRenderer)}
        }
        return .blocked(.screenList)
    }
}


