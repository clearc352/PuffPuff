import AppKit

/// Resolution-independent, appearance-aware art for Settings. No frame clock, renderer or input.
@MainActor enum SettingsInk {
    static func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    static func pair(_ day: Int, _ night: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
    static let paper = pair(0xF5F8FC, 0x171D27)
    static let panel = pair(0xFFFFFF, 0x252D3A)
    static let text = pair(0x142F4B, 0xF1F7FF)
    static let secondary = pair(0x53667B, 0xB5C5D9)
    static let accent = pair(0x0769B2, 0x89D6FF)
    static let line = pair(0xDFE7EE, 0x3C4759)
    static let tab = pair(0xDEEDFF, 0x223F60)
    static let foam = pair(0xF4FBFF, 0x21384F)
    static var highContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    static func gradient(_ path: NSBezierPath, _ colors: [NSColor], angle: CGFloat = -66) {
        if let gradient = NSGradient(colors: colors) { gradient.draw(in: path, angle: angle) }
    }
    static func roundedFont(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
}

@MainActor final class SettingsPaper: NSView {
    override func draw(_ rect: NSRect) {
        SettingsInk.paper.setFill(); rect.fill()
    }
}

@MainActor final class SettingsGroup: NSView {
    override func draw(_ rect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 17, yRadius: 17)
        SettingsInk.panel.setFill(); box.fill()
        (SettingsInk.highContrast ? NSColor.labelColor : SettingsInk.line).setStroke()
        box.lineWidth = 0.8; box.stroke()
    }
}

/// The puffer's iris, peach fins and lilac spines are the colour cues. Row
/// marks float in a light pool; tabs and inline actions use open silhouettes.
@MainActor enum TideGlyph: Int {
    case desktop, petting, info, eye, cursor, pulse, spark, bubble, hand, papers, tools, guide, drag

    private var tint: NSColor {
        switch self {
        case .petting: SettingsInk.pair(0xC04267,0xFF98B7)
        case .pulse, .cursor: SettingsInk.pair(0x007B81,0x65E3D7)
        case .spark, .info: SettingsInk.pair(0x7151C5,0xC6AEFF)
        case .hand: SettingsInk.pair(0xB65526,0xFFB678)
        default: SettingsInk.pair(0x1769B2,0x8DD3FF)
        }
    }

    func template() -> NSImage? {
        let image = PufferMenuMark.template(width:17, height:17) { _ in
            draw(in:.init(x:0,y:0,width:17,height:17), flipped:true, style:.template)
        }
        image?.accessibilityDescription = nil // The adjacent label supplies the action name.
        return image
    }

    enum Style { case tile, selected, inactive, template }

    func draw(in rect: CGRect, flipped: Bool = false, style: Style = .tile) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: flipped ? rect.minY : rect.maxY)
        transform.scaleX(by: rect.width/24, yBy: (flipped ? 1 : -1) * rect.height/24)
        transform.concat()
        let ink: NSColor
        switch style {
        case .tile: ink = SettingsInk.highContrast ? .labelColor : tint
        case .selected: ink = SettingsInk.accent
        case .inactive: ink = SettingsInk.secondary
        case .template: ink = .black
        }
        let blue = style == .template ? ink : SettingsInk.pair(0x138EAD,0x7AEBF9)
        let accent = style == .template ? ink : (style == .tile ? tint : ink)
        func circle(_ x:CGFloat, _ y:CGFloat, _ radius:CGFloat, _ fill:NSColor) {
            fill.setFill()
            NSBezierPath(ovalIn:.init(x:x-radius,y:y-radius,width:2*radius,height:2*radius)).fill()
        }
        func stroke(_ path:NSBezierPath, _ width:CGFloat = 1.7, _ color:NSColor? = nil) {
            path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
            (color ?? ink).setStroke(); path.stroke()
        }
        func line(_ points:(CGFloat,CGFloat)...) {
            let path = NSBezierPath()
            for (i,xy) in points.enumerated() {
                let p = CGPoint(x:xy.0, y:xy.1)
                if i == 0 { path.move(to:p) } else { path.line(to:p) }
            }
            stroke(path)
        }
        func heart(_ x:CGFloat, _ y:CGFloat, _ scale:CGFloat, _ color:NSColor) {
            let path = NSBezierPath()
            path.move(to:.init(x:0,y:7.7))
            path.curve(to:.init(x:0,y:-4.3),controlPoint1:.init(x:-15,y:-1.2),controlPoint2:.init(x:-6,y:-11))
            path.curve(to:.init(x:0,y:7.7),controlPoint1:.init(x:6,y:-11),controlPoint2:.init(x:15,y:-1.2))
            path.close()
            var t = AffineTransform(); t.translate(x:x, y:y); t.scale(scale)
            path.transform(using:t)
            color.setFill(); path.fill()
        }
        if style == .tile {
            circle(12,12,11.75,accent.withAlphaComponent(0.125))
        }
        switch self {
        case .desktop:
            let screen = NSBezierPath(roundedRect:.init(x:1.8,y:3.7,width:20.4,height:14.2),xRadius:3.7,yRadius:3.7)
            stroke(screen,2.0)
            let wave = NSBezierPath()
            wave.move(to:.init(x:5.8,y:12.35))
            wave.curve(to:.init(x:18.2,y:11.2),controlPoint1:.init(x:10.2,y:6.9),controlPoint2:.init(x:13.2,y:16.7))
            stroke(wave,2.0,style == .selected ? blue : ink)
            line((12,18),(12,21)); line((8.3,21),(15.7,21))
        case .petting:
            if style == .tile {
                heart(12,10.8,0.75,ink)
                let wave = NSBezierPath(); wave.move(to:.init(x:6.2,y:16.1))
                wave.curve(to:.init(x:17.8,y:16.1),controlPoint1:.init(x:8.35,y:19.75),controlPoint2:.init(x:15.65,y:19.75))
                stroke(wave,1.6)
            } else {
                heart(10.5,12.6,1,ink)
                circle(19.75,4.3,1.75,style == .selected ? blue : ink)
                circle(21.6,8.5,1.04,ink)
            }
        case .info:
            let ring = NSBezierPath(ovalIn:.init(x:2.5,y:2.5,width:19,height:19))
            stroke(ring,2)
            circle(12,7.5,1.42,ink)
            line((10.7,11.35),(12,11.35),(12,16.65),(13.5,16.65))
        case .eye:
            let outline = NSBezierPath()
            outline.move(to:.init(x:3.8,y:12))
            outline.curve(to:.init(x:20.2,y:12),controlPoint1:.init(x:7.4,y:4.9),controlPoint2:.init(x:16.6,y:4.9))
            outline.curve(to:.init(x:3.8,y:12),controlPoint1:.init(x:16.6,y:19.1),controlPoint2:.init(x:7.4,y:19.1))
            outline.close(); stroke(outline)
            circle(12,12,3.25,ink); circle(12.9,10.75,0.93,SettingsInk.panel)
        case .cursor:
            line((5.5,5.7),(10.1,18.7),(12.45,13.1),(18,10.75),(5.5,5.7))
            line((13,13.65),(17.45,18.05)); line((14.4,6.35),(15.35,4.55)); line((17.9,8.15),(19.65,7.4))
        case .pulse:
            for (x,dy) in [(4.9,1.25),(8.4,4.1),(12,6.8),(15.6,3.55),(19.1,1.25)] as [(CGFloat,CGFloat)] {
                line((x,12-dy),(x,12+dy))
            }
        case .spark:
            let star = NSBezierPath()
            star.move(to:.init(x:10.3,y:4.4))
            star.curve(to:.init(x:17.2,y:13),controlPoint1:.init(x:10.95,y:10.3),controlPoint2:.init(x:12.2,y:11.55))
            star.curve(to:.init(x:10.3,y:20.2),controlPoint1:.init(x:12.45,y:14.3),controlPoint2:.init(x:11.2,y:15.25))
            star.curve(to:.init(x:3.55,y:13),controlPoint1:.init(x:9.45,y:15.4),controlPoint2:.init(x:8.45,y:14.25))
            star.curve(to:.init(x:10.3,y:4.4),controlPoint1:.init(x:8.6,y:11.5),controlPoint2:.init(x:9.5,y:10.15))
            ink.setFill(); star.fill()
            line((17,5.1),(17,9.55)); line((14.8,7.3),(19.2,7.3)); circle(18.15,16.8,1.1,ink)
        case .bubble:
            let bubble = NSBezierPath()
            bubble.move(to:.init(x:6.6,y:15.65))
            bubble.curve(to:.init(x:19.7,y:11.1),controlPoint1:.init(x:-1.1,y:4.45),controlPoint2:.init(x:19.7,y:1.35))
            bubble.curve(to:.init(x:10,y:17.1),controlPoint1:.init(x:19.7,y:14.85),controlPoint2:.init(x:15.5,y:17.9))
            bubble.line(to:.init(x:6.3,y:18.95)); bubble.close(); stroke(bubble)
            heart(12,11.35,0.41,ink)
        case .hand:
            let body = NSBezierPath()
            body.move(to:.init(x:8.55,y:13))
            body.line(to:.init(x:8.55,y:6))
            body.curve(to:.init(x:11.7,y:6),controlPoint1:.init(x:8.55,y:3.85),controlPoint2:.init(x:11.7,y:3.85))
            body.line(to:.init(x:11.7,y:9.2)); body.line(to:.init(x:16.4,y:10.1))
            body.curve(to:.init(x:17.1,y:18.9),controlPoint1:.init(x:20.85,y:10.65),controlPoint2:.init(x:18.05,y:17.95))
            body.line(to:.init(x:10.55,y:18.9)); body.line(to:.init(x:5.15,y:12.9))
            body.curve(to:.init(x:8.55,y:13),controlPoint1:.init(x:4.05,y:11.15),controlPoint2:.init(x:5.65,y:9.5))
            body.close(); stroke(body)
            line((11.7,9.2),(11.7,11.9)); line((14.9,9.95),(14.9,12.55))
        case .papers:
            let paper = NSBezierPath(roundedRect:.init(x:6.45,y:4.55,width:11.1,height:14.9),xRadius:2.2,yRadius:2.2)
            stroke(paper); line((9.6,8.7),(14.4,8.7)); line((9.6,12),(14.4,12)); line((9.6,15.3),(12.75,15.3))
        case .tools:
            stroke(NSBezierPath(ovalIn:.init(x:2.5,y:2.5,width:19,height:19)),1.9)
            line((5.2,12.8),(8.35,12.8),(10.55,8),(13.5,16.1),(15.6,12.8),(18.8,12.8))
        case .guide:
            let page = NSBezierPath()
            page.move(to:.init(x:12,y:6.55)); page.line(to:.init(x:12,y:20.55))
            for side:CGFloat in [-1,1] {
                let x = 12 + 10*side
                page.move(to:.init(x:12,y:6.55)); page.curve(to:.init(x:x,y:4.65),
                    controlPoint1:.init(x:12+4*side,y:3.3),controlPoint2:.init(x:12+7*side,y:3.3))
                page.line(to:.init(x:x,y:18.65)); page.curve(to:.init(x:12,y:20.55),
                    controlPoint1:.init(x:12+7*side,y:17.2),controlPoint2:.init(x:12+4*side,y:17.2))
            }
            stroke(page,1.9)
        case .drag:
            line((12,2),(12,22)); line((2,12),(22,12))
            line((8,6),(12,2),(16,6)); line((8,18),(12,22),(16,18))
            line((6,8),(2,12),(6,16)); line((18,8),(22,12),(18,16))
        }
    }
}


@MainActor final class TideIcon: NSView {
    let glyph: TideGlyph
    init(_ glyph: TideGlyph, size: CGFloat = 30) {
        self.glyph = glyph
        super.init(frame:.zero)
        widthAnchor.constraint(equalToConstant:size).isActive = true
        heightAnchor.constraint(equalToConstant:size).isActive = true
        setAccessibilityElement(false)
    }
    override func draw(_ dirtyRect: NSRect) { glyph.draw(in: bounds) }
    required init?(coder:NSCoder) { nil }
}

@MainActor final class SettingsNavButton: NSButton {
    var moveSelection: ((Int) -> Void)?
    var current = false {
        didSet { state = current ? .on : .off; needsDisplay = true }
    }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect:rect,xRadius:12,yRadius:12)
        if current || isHighlighted {
            SettingsInk.tab.setFill(); path.fill()
            if SettingsInk.highContrast { NSColor.labelColor.setStroke(); path.stroke() }
        }
        let font = NSFont.systemFont(ofSize: 13.5, weight: current ? .semibold : .medium)
        let text = NSAttributedString(string:title, attributes:[.font:font, .foregroundColor:current ? SettingsInk.accent : SettingsInk.secondary])
        let x = (bounds.width - text.size().width - 25) / 2
        TideGlyph(rawValue:tag)?.draw(in:CGRect(x:x,y:bounds.midY - 9,width:18,height:18),flipped:isFlipped,style:current ? .selected : .inactive)
        text.draw(at:.init(x:x+25,y:(bounds.height-text.size().height)/2))
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 124,125: moveSelection?(1)
        case 123,126: moveSelection?(-1)
        default: super.keyDown(with:event)
        }
    }
}

@MainActor final class SizeChoice: NSButton {
    var step: ((Int) -> Void)?
    override func draw(_ dirtyRect: NSRect) {
        let chosen = state == .on
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        if chosen || isHighlighted {
            (chosen ? SettingsInk.color(0x1674C5) : SettingsInk.tab).setFill()
            shape.fill()
        }
        if chosen && SettingsInk.highContrast { NSColor.labelColor.setStroke(); shape.stroke() }
        let font = SettingsInk.roundedFont(13.5, weight: chosen ? .bold : .semibold)
        let text = NSAttributedString(string:title, attributes:[.font:font,.foregroundColor:chosen ? NSColor.white : SettingsInk.text])
        text.draw(at:.init(x:(bounds.width-text.size().width)/2,y:(bounds.height-text.size().height)/2))
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 124,125: step?(1)
        case 123,126: step?(-1)
        default: super.keyDown(with:event)
        }
    }
}

/// A flat underwater vignette. The scale-dependent portrait is a transparent offline render
/// of the same USDZ as the desktop pet. No scene, timer or renderer is added to Settings.
@MainActor final class PearlReef: NSView {
    let hasFish: Bool
    var scale: PetDisplayScale = .standard {
        didSet { if scale != oldValue { needsDisplay = true } }
    }
    private lazy var portrait: NSImage? = {
        let url = Bundle.main.url(forResource:"PuffPuffPortrait",withExtension:"png")
            ?? Bundle.main.url(forResource:"PuffPuffSettings",withExtension:"png")
        return url.flatMap(NSImage.init(contentsOf:))
    }()
    init(fish: Bool) {
        self.hasFish = fish
        super.init(frame:.zero)
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        let b = bounds, w = b.width, h = b.height
        let edge = NSBezierPath(roundedRect:b.insetBy(dx:0.5,dy:0.5),xRadius:19,yRadius:19)
        NSGraphicsContext.saveGraphicsState()
        edge.addClip()
        let blue = SettingsInk.pair(0xB7EBFF,0x25547C)
        let lilac = SettingsInk.pair(0xC9D1FF,0x474780)
        SettingsInk.gradient(edge,[SettingsInk.pair(0xE0F5FF,0x1E374F),blue,lilac],angle:7)
        // Light shafts, two shells of water, and a pair of sea fans along the bottom.
        for (x, d) in [(w-50,36.0),(w-110,15.0),(w-132,60.0)] {
            let ray = NSBezierPath()
            ray.move(to:.init(x:x,y:h));ray.line(to:.init(x:x+d,y:h))
            ray.line(to:.init(x:x+d-h*0.7,y:0));ray.line(to:.init(x:x-h*0.96,y:0));ray.close()
            SettingsInk.gradient(ray,[NSColor.white.withAlphaComponent(0),NSColor.white.withAlphaComponent(0.14)],angle:90)
        }
        for (y,color) in [(0.30,SettingsInk.pair(0x71CAFF,0x38699D)),(0.20,SettingsInk.pair(0x70D9E6,0x216992))] {
            let wave = NSBezierPath()
            wave.move(to:.init(x:0,y:h*0.10))
            wave.curve(to:.init(x:w,y:h*y),controlPoint1:.init(x:w*0.38,y:-h*0.23),controlPoint2:.init(x:w*0.73,y:h*(0.80-y)))
            wave.line(to:.init(x:w,y:0)); wave.line(to:.zero); wave.close()
            color.withAlphaComponent(0.34).setFill(); wave.fill()
        }
        func leaf(_ x:CGFloat,_ y:CGFloat,_ dx:CGFloat,_ dy:CGFloat,_ width:CGFloat,_ tone:NSColor) {
            let p = NSBezierPath(); p.move(to:.init(x:x,y:y))
            p.curve(to:.init(x:x+dx,y:y+dy),controlPoint1:.init(x:x-width+dx*0.4,y:y+dy*0.2),controlPoint2:.init(x:x+dx-width,y:y+dy))
            p.curve(to:.init(x:x,y:y),controlPoint1:.init(x:x+dx+width,y:y+dy*1.02),controlPoint2:.init(x:x+width+dx*0.6,y:y+dy*0.35))
            tone.setFill(); p.fill()
        }
        let teal = SettingsInk.pair(0x51BBC7,0x217F98),indigo = SettingsInk.pair(0x8F99F1,0x635FAF)
        leaf(w-18,-7,-25,60,13,indigo.withAlphaComponent(0.58))
        leaf(w-24,-7,18,84,17,teal.withAlphaComponent(0.68))
        leaf(w-29,-7,-39,37,15,teal.withAlphaComponent(0.79))
        leaf(w-19,-9,33,57,16,indigo.withAlphaComponent(0.89))
        leaf(w-53,-11,-43,26,10,indigo.withAlphaComponent(0.65))
        for (dx,y,d) in [(213.0,0.38,10.0),(228,0.53,6),(205,0.76,16),(184,0.89,5),(54,0.74,7),(32,0.84,13)] {
            let r = CGRect(x:w-dx,y:h*y,width:d,height:d)
            let dot = NSBezierPath(ovalIn:r)
            NSColor.white.withAlphaComponent(0.16).setFill();dot.fill()
            NSColor.white.withAlphaComponent(0.58).setStroke();dot.lineWidth=1;dot.stroke()
            NSColor.white.withAlphaComponent(0.88).setFill()
            NSBezierPath(ovalIn:.init(x:r.minX+d*0.2,y:r.minY+d*0.56,width:d*0.21,height:d*0.21)).fill()
        }
        if hasFish, let portrait {
            NSGraphicsContext.current?.imageInterpolation = .high
            let width = min(154, h*0.9) * CGFloat(scale.rawValue) / 100
            let height = width * portrait.size.height / portrait.size.width
            let cx = w-127, cy = h*0.52
            let shade = NSShadow(); shade.shadowColor = SettingsInk.color(0x203B6B,0.21)
            shade.shadowBlurRadius=9; shade.shadowOffset = .init(width:0,height:-6)
            NSGraphicsContext.saveGraphicsState()
            shade.set()
            portrait.draw(in:.init(x:cx-width/2,y:cy-height/2,width:width,height:height),
                          from:.zero,operation:.sourceOver,fraction:1)
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.restoreGraphicsState()
        (SettingsInk.highContrast ? NSColor.labelColor : SettingsInk.accent.withAlphaComponent(0.08)).setStroke()
        edge.stroke()
    }
}

@MainActor final class SizePlate: NSView {
    override func draw(_ dirtyRect: NSRect) {
        SettingsInk.panel.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect:bounds,xRadius:13,yRadius:13).fill()
    }
}
