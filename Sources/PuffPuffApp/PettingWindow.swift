import AppKit
import PuffPuffInteraction
import RealityKit
import SwiftUI
import os

@MainActor
private struct PufferView: View {
    static let renderScale: CGFloat = 2
    static let cameraPosition: SIMD3<Float> = [0, 0, 0.52]

    let root: Entity
    let didMount: (RealityViewCameraContent) -> Void

    var body: some View {
        GeometryReader { geometry in
            render(in: geometry.size)
        }
    }

    private func render(in viewportSize: CGSize) -> some View {
        RealityView { content in
            let camera = PerspectiveCamera()
            camera.look(at: .zero, from: Self.cameraPosition, relativeTo: nil)
            content.add(camera)

            let light = DirectionalLight()
            light.light.intensity = 2_600
            light.look(at: .zero, from: [0.35, 0.5, 0.65], relativeTo: nil)
            content.add(light)
            content.add(root)
            didMount(content)
        }
        // Render at twice the viewport size and resolve it back to the panel's logical size.
        .frame(width: viewportSize.width * Self.renderScale, height: viewportSize.height * Self.renderScale)
        .scaleEffect(1 / Self.renderScale)
        .frame(width: viewportSize.width, height: viewportSize.height)
        .background(.clear)
        .accessibilityLabel("PuffPuff pufferfish")
    }
}

@MainActor
private final class DragSurface: NSView {
    var receiving: ((TouchSnapshot, CGPoint?) -> Void)?
    var pick: ((CGPoint) -> PetSurfaceHit)?
    var headEvent: ((NSEvent.EventType, CGPoint) -> Void)?
    var route: ((CGPoint) -> Bool)?
    var eyeClick: ((PetEyeSide,CGPoint)->Void)?
    var eyeStarted:(()->Void)?
    private var eyePress:EyePress?
    var holdsEye:Bool {eyePress != nil}
    func verifyEye(at screen:CGPoint) {
        guard var held=eyePress,let window else{return}
        let hit=pick?(window.convertPoint(fromScreen:screen))
        held.sample(screen,eye:hit?.eye,visible:route?(screen)==true);eyePress=held
    }
    var finEvent: ((NSEvent.EventType,PectoralSide?,CGPoint)->Bool)?
    private(set) var holdsFin=false
    func verifyFin(at screen:CGPoint) {
        guard holdsFin,let window else{return}
        let side = route?(screen)==true ? pick?(window.convertPoint(fromScreen:screen)).fin:nil
        _=finEvent?(.leftMouseDragged,side,screen)
    }
    var rawHeadOnly = false
    private(set) var headSequence = false
    var ownsSequence: Bool { presses.anchor != nil || headSequence || isDragging || holdsEye || holdsFin }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var isDragging = false // legacy native belly contact, not a window grab
    private var presses = PetDoublePress()
    private var skinSequence=false
    var skinEvent:((NSEvent.EventType,CGPoint)->Void)?
    var skinCancelled:(()->Void)?
    var gestureCancelled:(()->Void)?
    private func cancelActions(){
        if isDragging {receiving?(TouchSnapshot(uptime:now(),end:.cancelled),nil)}
        if skinSequence {skinCancelled?()}
        gestureCancelled?()
        skinSequence=false;isDragging=false;eyePress=nil;holdsFin=false
    }
    func auditAnchor(){
        guard !headSequence,let anchor=presses.anchor,let window else{return}
        // A confirmed second press belongs to its acquired mesh point, even if
        // the animated silhouette moves out from under it before the drag.
        if !presses.retainsAnchor(clear: route?(anchor) == true,
                                  onSurface: skinSequence || (pick?(window.convertPoint(fromScreen: anchor)) ?? .empty) != .empty) {
            cancelActions();presses.reset()
        }
    }
    var pointerMoved: ((CGPoint) -> Void)?
    private var pointerArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeAlways,.mouseMoved,.mouseEnteredAndExited],owner:self)
        addTrackingArea(area); pointerArea = area
        super.updateTrackingAreas()
    }
    override func mouseMoved(with event: NSEvent) { pointerMoved?(event.locationInWindow) }
    override func mouseEntered(with event: NSEvent) { pointerMoved?(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { pointerMoved?(event.locationInWindow) }

    override func mouseDown(with event: NSEvent) { local(.leftMouseDown,event) }
    override func mouseDragged(with event: NSEvent) { local(.leftMouseDragged,event) }
    override func mouseUp(with event: NSEvent) { local(.leftMouseUp,event) }

    private func local(_ type: NSEvent.EventType,_ event:NSEvent) {
        let screen = event.window?.convertPoint(toScreen:event.locationInWindow) ?? NSEvent.mouseLocation
        dispatch(type,screen:screen,count:event.clickCount)
    }

    // The small native acquisition window and this render-attached view share a single owner.
    // This is an in-process function call, never re-posting a system event.
    func dispatch(_ type:NSEvent.EventType,screen:CGPoint,count:Int) {
        guard let window else {return}
        let local=window.convertPoint(fromScreen:screen)
        if type == .leftMouseDown {
            guard !ownsSequence,route?(screen)==true,let hit=pick?(local),hit != .empty else{
                if !ownsSequence {presses.reset()};return
            }
            presses.begin(screen,at:now(),count:count,interval:NSEvent.doubleClickInterval)
            if let eye=hit.eye {eyeStarted?();eyePress=EyePress(eye:eye,down:screen)}
            else if let side=hit.fin {holdsFin=(finEvent?(type,side,screen)==true)}
            else {
                skinSequence=true
                if hit.belly != nil && !rawHeadOnly && receiving != nil {isDragging=true}
            }
        }
        guard ownsSequence else{return}
        if headSequence {
            headEvent?(type,screen)
            if type == .leftMouseUp {resetDrag()}
            return
        }
        if type == .leftMouseDragged, let a=presses.anchor, presses.track(screen) {
            guard route?(a) == true else {
                cancelActions();presses.reset();return
            }
            cancelActions();presses.reset();headSequence=true
            headEvent?(.leftMouseDown,a);headEvent?(.leftMouseDragged,screen);return
        }
        let hit = route?(screen)==true ? pick?(local) ?? .empty : .empty
        if skinSequence {
            if (type == .leftMouseUp && route?(screen)==true) || (hit != .empty && hit.eye==nil && hit.fin==nil) {skinEvent?(type,local)}
            else {skinCancelled?();skinSequence=false}
        }
        if holdsFin {
            if type != .leftMouseDown {
                _=finEvent?(type,hit.fin,screen)
                if type == .leftMouseUp {holdsFin=false}
            }
        } else if eyePress != nil {
            verifyEye(at:screen)
            if type == .leftMouseUp {
                let valid=eyePress.flatMap{$0.eligible ? $0.eye:nil}
                eyePress=nil
                if let valid {eyeClick?(valid,local)}
            }
        } else if isDragging {
            let p=convert(local,from:nil)
            let pos=bounds.width>0 && bounds.height>0 ? SIMD2((p.x-bounds.minX)/bounds.width,(p.y-bounds.minY)/bounds.height) : nil
            if type == .leftMouseUp {
                receiving?(TouchSnapshot(uptime:now(),end:.released,allowsTap:pos != nil,releasePosition:pos),local)
            } else if let pos {
                receiving?(TouchSnapshot(uptime:now(),contact:TouchContact(identity:0,x:pos.x,y:pos.y)),local)
            }
        }
        if type == .leftMouseUp {
            presses.finish(screen,eligible:hit != .empty)
            skinSequence=false;isDragging=false;eyePress=nil;holdsFin=false
        }
    }

    func resetDrag() {
        skinCancelled?()
        presses.reset();skinSequence=false;isDragging=false;headSequence=false;eyePress=nil;holdsFin=false
    }

}

/// A native, nonactivating hit region. Even if cursor/presentation updates arrive out of order,
/// the visual pet window can NEVER swallow a click in its large transparent margin.
@MainActor
private final class GripInputView:NSView{
    var input:((NSEvent.EventType,CGPoint,Int)->Void)?
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with event:NSEvent){send(.leftMouseDown,event)}
    override func mouseDragged(with event:NSEvent){send(.leftMouseDragged,event)}
    override func mouseUp(with event:NSEvent){send(.leftMouseUp,event)}
    private func send(_ type:NSEvent.EventType,_ event:NSEvent){
        guard let w=window else{return}
        input?(type,w.convertPoint(toScreen:event.locationInWindow),event.clickCount)
    }
}
@MainActor
private final class GripInputPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}

@MainActor
final class PettingWindow {
    enum ModelStatus {
        case hidden
        case loading
        case ready
        case unavailable
        case pettingUnavailable
    }

    private enum ModelError: LocalizedError {
        case missingBounds
        case missingSurface(String)

        var errorDescription: String? {
            switch self {
            case .missingBounds: "The pufferfish has no visible bounds."
            case .missingSurface(let name): "No model surfaces were found for \(name)."
            }
        }
    }

    private struct BellyRegion {
        let surfaces: Set<ObjectIdentifier>
        let bounds: BoundingBox
    }

    private(set) var displayScale: PetDisplayScale
    private static let modelExtent: Float = 0.44
    private static let restingYaw = Float(IdleFacing.authoredYaw)
    private let log = Logger(subsystem: "local.puffpuff", category: "Model")
    private let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: PetDisplayScale.standard.windowSize),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private let dragSurface = DragSurface()
    private var gripPanel: GripInputPanel?
    private var fullyPassThrough=false
    private var eyeFollow=EyeFollow(), eyeReflex=EyeTouchReflex(), eyeAnchor:CGPoint?
    var onEyeClick:(()->Void)?
    func eyeTouchFrame(at t:Double)->EyeTouchFrame {eyeReflex.frame(at:t)}
    func cancelEye(){eyeFollow.cancel();eyeReflex.cancel();eyeAnchor=nil}
    private var finPlay=FinHighFive()
    var finAllowed:(()->Bool)?
    var onFinStart:(()->Void)?
    var onEyeStart:(()->Void)?
    var nativeOwner: Bool {dragSurface.ownsSequence}
    var hasFinPress:Bool {dragSurface.holdsFin}
    var hasEyePress:Bool {dragSurface.holdsEye}
    var holdsSkinPress:Bool {nativeSkin.isHeld}
    var clickedEyeActive:Bool {eyeFollow.isActive || dragSurface.holdsEye}
    func finFrame(at t:Double)->FinHighFiveFrame {finPlay.frame(at:t)}
    func cancelFin(){finPlay.cancel()}
    var playPointer:CGPoint {NSEvent.mouseLocation}
    var snoutLocal:CGPoint? {
        if let compactScene, let p=compactScene.snoutPoint {return compactScene.view.convert(p,to:nil)}
        // The alternate renderer is only eligible when its nearest visible mesh confirms
        // the projected center. Never use a synthetic screen-space snout rectangle.
        if let authoredRoot, let sceneContent,
           let q=sceneContent.project(point:authoredRoot.convert(position:NoseTeasePatch.anchor,to:nil),to:.local) {
            return CGPoint(x:q.x/PufferView.renderScale,y:panel.frame.height-q.y/PufferView.renderScale)
        }
        return nil
    }
    func teaseFrame(_ session:inout NoseTeaseSession, at t:Double, allowed:Bool)->NoseTeaseFrame {
        let cursor=playPointer,w=Double(panel.frame.width)*0.63, pt=SIMD2(Double(cursor.x),Double(cursor.y))
        guard allowed,!fullyPassThrough,panel.isVisible,panel.frame.contains(cursor),let local=snoutLocal else{
            return session.step(at:t,pointer:pt,snout:.zero,modelWidth:w,onSnout:false,available:false)
        }
        let center=panel.convertPoint(toScreen:local), sn=SIMD2(Double(center.x),Double(center.y))
        // Reject remote desktop pointer early; do not query WindowServer at rest away from this pet.
        guard simd_distance(pt,sn)<=0.52*w, session.requiresProof(distance:simd_distance(pt,sn),modelWidth:w) else {return session.step(at:t,pointer:pt,snout:sn,modelWidth:w,onSnout:false,available:false)}
        let tip=evidence(at:center)
        let pointer=hypot(center.x-cursor.x,center.y-cursor.y)<0.01 ? tip:evidence(at:cursor)
        return session.step(at:t,pointer:pt,snout:sn,modelWidth:w,onSnout:pointer.hit == .snout,
                            available:tip.available && tip.hit == .snout && pointer.available)
    }
    private var lastPlay=PetPlayFrame.rest
    private var lastLook=SIMD2<Float>.zero
    private var eyeAcquisitionAllowed=true, fallbackEyesReady=true
    private var lastRoute:(time:TimeInterval,frame:CGRect,point:CGPoint,answer:Bool)?
    private func route(at screen:CGPoint, fresh:Bool=false)->Bool {
        guard !fullyPassThrough,panel.frame.contains(screen),panel.isVisible,modelStatus == .ready else{return false}
        let t=ProcessInfo.processInfo.systemUptime
        // Coalesce only same-point checks within a single event/frame; a new press/release
        // always asks the Window Server again, irrespective of this short cache.
        if !fresh,let v=lastRoute,v.frame==panel.frame,v.point==screen,t-v.time<0.010{return v.answer}
        let answer=PetWindowOwnership.visible(screen,render:panel,grip:gripPanel)
        lastRoute=(t,panel.frame,screen,answer);return answer
    }
    struct PointerEvidence {
        let local:CGPoint
        let hit:PetSurfaceHit
        let route:PetWindowOwnership.Route
        let within:Bool
        let paused:Bool
        var bellyPoint:SIMD3<Float>? = nil
        let verifiedAt = ProcessInfo.processInfo.systemUptime
        var available:Bool {route.frame != nil}
        var rawBellyX:Double? { BellyCheekPatch.horizontal(hit,bellyPoint) }
    }
    private var recentMovedFrames:[(TimeInterval,CGRect)]=[]
    var pointerEvidence: PointerEvidence {evidence(at:playPointer)}
    // Share only the geometry-free route computation; no cross-event or time-based
    // cache of WindowServer ownership, including during a fading bubble.
    private func presentedRoute(at screen:CGPoint)->(within:Bool,route:PetWindowOwnership.Route) {
        let t=ProcessInfo.processInfo.systemUptime
        let visible=panel.isVisible && modelStatus == .ready
        let recent=recentMovedFrames.filter{t-$0.0<=0.09}.map(\.1)
        let within=visible && (panel.frame.contains(screen) || recent.contains(where:{$0.contains(screen)}))
        let result:PetWindowOwnership.Route = within && !fullyPassThrough ?
            PetWindowOwnership.route(screen,render:panel,grip:gripPanel,recentFrames:recent) : .blocked(.offWindow)
        return (within,result)
    }
    func hasPresentedRoute(at screen:CGPoint)->Bool {presentedRoute(at:screen).route.frame != nil}
    func currentVisualEvidence(_ sample:PointerEvidence?)->PointerEvidence {
        let p=playPointer
        if let sample,let f=sample.route.frame,f==panel.frame,
           CGPoint(x:f.minX+sample.local.x,y:f.minY+sample.local.y)==p,
           ProcessInfo.processInfo.systemUptime-sample.verifiedAt<0.004 {return sample}
        return evidence(at:p)
    }
    func evidence(at screen:CGPoint)->PointerEvidence {
        let (within,result)=presentedRoute(at:screen)
        guard let presented=result.frame else {
            return .init(local:panel.convertPoint(fromScreen:screen),hit:.empty,route:result,within:within,paused:fullyPassThrough)
        }
        let local=CGPoint(x:screen.x-presented.minX,y:screen.y-presented.minY)
        var surface:SIMD3<Float>?
        let found=hit(atWindowPoint:local,bellyPoint:&surface)
        return .init(local:local,hit:found,route:result,within:within,paused:false,bellyPoint:surface)
    }
    // Reuse this exact ownership verdict. Only a previously acquired raw belly may
    // retain a seam edge where the soft deformation revealed neighbouring body skin.
    // Never search a wider rectangle or accept a fresh, blank, eye, fin or covered sample.
    func routedBellyPatch(_ evidence:PointerEvidence,continuing:Bool)->(horizontal:Double,point:SIMD3<Float>?)? {
        guard evidence.available && !evidence.paused else{return nil}
        if let x=evidence.rawBellyX{return (x,evidence.bellyPoint)}
        guard continuing,BellyCheekPatch.nearEdge(evidence.hit,evidence.bellyPoint),let compactScene else{return nil}
        let local=compactScene.view.convert(evidence.local,from:nil)
        var p:SIMD3<Float>?
        guard let x=compactScene.hit(local,bellyPoint:&p,withoutSkin:true).belly else{return nil}
        return (x,p)
    }
    var pointerRouteAvailable:Bool {pointerEvidence.available}
    /// Sample only real mesh hits, in panel-local logical points. This is a bounded
    /// placement preflight, not a timer or a source of points, animation or haptics.
    enum CrownCheck { case usable, covered([CGPoint]), uncertain }
    func checkDisplayedCrown(requireAll: Bool = false) -> CrownCheck {
        guard panel.isVisible,modelStatus == .ready,!fullyPassThrough else{return .uncertain}
        let size=panel.frame.size
        var hits:[CGPoint]=[]
        for yy in stride(from:0.46,through:0.88,by:0.035) {
            for xx in stride(from:0.16,through:0.84,by:0.05) {
                let p=CGPoint(x:size.width*xx,y:size.height*yy)
                if hit(atWindowPoint:p).pettingHead != nil {hits.append(p)}
            }
        }
        guard !hits.isEmpty else{return .uncertain}
        // Evenly sample the full visible mesh instead of treating the whole window as fish.
        let sample = requireAll ? hits : (0..<min(15,hits.count)).map{hits[$0*(hits.count-1)/max(1,min(15,hits.count)-1)]}
        var covered=0
        for p in sample {
            switch PetWindowOwnership.route(panel.convertPoint(toScreen:p),render:panel,grip:gripPanel) {
            case .visible:return .usable
            case .blocked(.aboveRenderer),.blocked(.nativeReceiver):covered+=1
            default:break
            }
        }
        return covered==sample.count ? .covered(hits) : .uncertain
    }
    /// Only on an explicit location check or at autonomous departure when
    /// the candidate overlaps a window. No timer, touch sampling, or new hit area.
    func pettingFootprint() -> PettingFootprint? {
        guard panel.isVisible, modelStatus == .ready, !fullyPassThrough else { return nil }
        var head: [CGPoint] = [], belly: [CGPoint] = []
        let size = panel.frame.size
        for y in 3...17 {
            for x in 3...17 {
                let p = CGPoint(x: size.width*CGFloat(x)/20, y: size.height*CGFloat(y)/20)
                let surface = hit(atWindowPoint: p)
                if surface.rubSurface.pettingHead != nil { head.append(p) }
                else if surface.belly != nil { belly.append(p) }
            }
        }
        return PettingFootprint(head: head, belly: belly)
    }

    /// A successful recovery now promises two usable, displayed centers.
    /// Check each again after the compositor has presented the new position.
    /// This does not change the deliberately more permissive launch policy.
    func checkDisplayedTargets() -> CrownCheck {
        guard let patches = pettingFootprint(),
              let head = PettingFootprint.core(patches.head),
              let belly = PettingFootprint.core(patches.belly) else { return .uncertain }
        var covered = false
        for local in [head, belly] {
            let point = panel.convertPoint(toScreen: local)
            switch PetWindowOwnership.route(point, render: panel, grip: gripPanel) {
            case .visible: break
            case .blocked(.aboveRenderer), .blocked(.nativeReceiver): covered = true
            default: return .uncertain
            }
        }
        return covered ? .covered(patches.head + patches.belly) : .usable
    }

    func swimObstacles() -> [CGRect]? {
        guard modelStatus == .ready, !fullyPassThrough, !nativeOwner else { return nil }
        return PetWindowOwnership.recoveryObstacles(render: panel, grip: gripPanel)
    }
    func recoveryDestination(_ crown:[CGPoint])->CGPoint? {
        guard let limits=travelLimits,let obstacles=PetWindowOwnership.recoveryObstacles(render:panel,grip:gripPanel) else{return nil}
        return PetRecoveryPlan.origin(from:origin,limits:limits,crown:crown,above:obstacles)
    }
    func setFullyPassThrough(_ enabled:Bool){
        fullyPassThrough=enabled;lastRoute=nil;cancelPointerSequence();cancelEye()
    }
    func updateEyeFollow(at time:TimeInterval,allowed:Bool)->SIMD2<Float>{
        eyeAcquisitionAllowed=allowed
        guard allowed,!fullyPassThrough,panel.isVisible,let anchor=eyeAnchor,
             route(at:panel.convertPoint(toScreen:anchor)) else{cancelEye();return .zero}
        let p=pointerLocation,size=panel.frame.size
        let target=SIMD2<Float>(Float((p.x-size.width*0.5)/max(8,size.width*0.34)),Float((p.y-size.height*0.52)/max(8,size.height*0.34)))
        let result=eyeFollow.advance(at:time,target:target,allowed:true)
        if !eyeFollow.isActive {eyeAnchor=nil}
        return result
    }
    private var nativeSkin=SkinPressDynamics()
    private var skinAnchor:CGPoint?
    func cancelSkinTouch(){nativeSkin.cancel();skinAnchor=nil}
    func skinEvent(_ type:NSEvent.EventType, at local:CGPoint){
        guard !fullyPassThrough,panel.isVisible,modelStatus == .ready,
              route(at:panel.convertPoint(toScreen:local),fresh:true) else{cancelSkinTouch();return}
        let t=dragSurface.now()
        if type == .leftMouseUp {
            nativeSkin.release(at:t);skinAnchor=nil;return
        }
        var point:SIMD3<Float>?
        let hit=hit(atWindowPoint:local,bellyPoint:&point)
        guard let contact=point,hit != .empty,hit.eye==nil,hit.fin==nil else{cancelSkinTouch();return}
        switch type {
        case .leftMouseDown:nativeSkin.begin(contact,at:t);skinAnchor=local
        case .leftMouseDragged:nativeSkin.move(contact,at:t);skinAnchor=local
        default:break
        }
    }
    func skinFrame(at t:Double)->SkinContactFrame {
        // Stationary presses still lose ownership immediately if another window covers them.
        if let p=skinAnchor,!route(at:panel.convertPoint(toScreen:p)) {cancelSkinTouch()}
        return nativeSkin.frame(at:t)
    }
    private var compactScene: CompactPetScene?
    private var modelRoot: Entity?
    private weak var authoredRoot: Entity?
    private var bodySurfaces: Set<ObjectIdentifier> = []
    private var modelLoad: Task<Void, Never>?
    private var sceneContent: RealityViewCameraContent?
    private var posingSurfaces: [PufferSurfacePose] = []
    private var bellyRegion: BellyRegion?
    private var lastSurfacePose = PetPose.rest
    private var lastMouth = MouthPose.rest
    private(set) var modelStatus = ModelStatus.hidden {
        didSet { modelStatusChanged?() }
    }
    var modelStatusChanged: (() -> Void)?

    var bubbleAnchor: NSPanel {panel}
    var isVisible: Bool { panel.isVisible }
    var origin: CGPoint { panel.frame.origin }
    var travelLimits: CGRect? {
        guard let screen = panel.screen ?? NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        return CGRect(
            origin: frame.origin,
            size: CGSize(
                width: max(0, frame.width - panel.frame.width), height: max(0, frame.height - panel.frame.height))
        )
    }
    var pointerLocation:CGPoint { panel.mouseLocationOutsideOfEventStream }
    var pointerSurface: PetSurfaceHit { pointerEvidence.hit }
    var panelSize: CGSize { panel.frame.size }
    var pointerIsOnBelly: Bool { pointerBellyHit != nil }
    var pointerBellyHit: Double? { pointerEvidence.hit.belly }

    init(scale: PetDisplayScale = .standard, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        displayScale = scale
        panel.setContentSize(scale.windowSize)
        dragSurface.now = now
        dragSurface.finEvent = { [weak self] event,side,screen in
            guard let self else{return false}
            let t=now()
            switch event {
            case .leftMouseDown:
                guard self.finAllowed?()==true, let side, self.finPlay.begin(side,at:screen,time:t) else{return false}
                self.onFinStart?();return true
            case .leftMouseDragged:self.finPlay.track(side,at:screen,time:t);return false
            case .leftMouseUp:return self.finPlay.end(side,at:screen,time:t)
            default:return false
            }
        }
        dragSurface.gestureCancelled = { [weak self] in self?.cancelFin(); self?.cancelSkinTouch() }
        dragSurface.skinEvent = { [weak self] event,local in self?.skinEvent(event,at:local) }
        dragSurface.skinCancelled = { [weak self] in self?.cancelSkinTouch() }
        dragSurface.route = { [weak self] screen in self?.route(at:screen,fresh:true) == true }
        dragSurface.eyeStarted = { [weak self] in self?.onEyeStart?() }
        dragSurface.eyeClick = { [weak self] side,local in
            guard let self else{return}
            let t=now();self.eyeAnchor=local;self.eyeFollow.begin(at:t);self.eyeReflex.click(side,at:t)
            self.onEyeClick?()
        }
        dragSurface.pointerMoved = { [weak self] point in self?.refreshPointerRouting(at:point) }
        dragSurface.pick = { [weak self] point in self?.hit(atWindowPoint: point) ?? .empty }
        panel.title = "PuffPuff"
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.becomesKeyOnlyIfNeeded = true
    }

    /// Resize the existing panel around its center, clamped to the current screen's usable frame.
    /// Do not tear down the live scene, timer, input generation, or current expression.
    func resize(to scale: PetDisplayScale) {
        guard scale != displayScale else { return }
        let screen = panel.screen ?? NSScreen.main
        displayScale = scale
        recentMovedFrames.removeAll()
        cancelEye();dragSurface.resetDrag();lastRoute=nil
        if let screen {
            panel.setFrame(scale.frame(centeredOn: panel.frame, inside: screen.visibleFrame), display: true)
        } else {
            panel.setContentSize(scale.windowSize)
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        compactScene?.view.needsDisplay = true
    }

    func show() {
        guard compactScene == nil, modelRoot == nil else {
            panel.orderFrontRegardless()
            return
        }
        if !ProcessInfo.processInfo.arguments.contains("--reference-renderer"),
            let url = Bundle.main.url(forResource: "PufferRuntime", withExtension: "usdz")
        {
            do {
                let compact = try CompactPetScene(size: displayScale.windowSize, extent: Self.modelExtent, restingYaw: Self.restingYaw, asset: url)
                let host = NSView(frame: CGRect(origin: .zero, size: displayScale.windowSize))
                for view in [compact.view, dragSurface] as [NSView] {
                    view.frame = host.bounds
                    view.autoresizingMask = [.width, .height]
                    host.addSubview(view)
                }
                compactScene = compact
                panel.contentView = host
                setDragHandler(nil)
                place()
                panel.orderFrontRegardless()
                modelStatus = .ready
                return
            } catch {
                log.warning("Lightweight scene unavailable; using reference renderer: \(error.localizedDescription, privacy: .public)")
            }
        }
        let root = Entity()
        modelRoot = root
        let content = NSView(frame: CGRect(origin: .zero, size: displayScale.windowSize))
        let scene = NSHostingView(
            rootView: PufferView(root: root) { [weak self] content in
                guard let self, self.modelRoot === root else { return }
                self.sceneContent = content
            })
        for view in [scene, dragSurface] as [NSView] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        panel.contentView = content
        setDragHandler(nil)
        place()
        panel.orderFrontRegardless()
        loadModel(into: root)
    }

    func hide() {
        recentMovedFrames.removeAll()
        cancelEye();lastLook = .zero;lastRoute=nil
        modelLoad?.cancel()
        modelLoad = nil
        setDragHandler(nil)
        panel.orderOut(nil)
        panel.contentView = nil
        compactScene = nil
        modelRoot = nil
        authoredRoot = nil
        bodySurfaces.removeAll()
        sceneContent = nil
        posingSurfaces.removeAll()
        bellyRegion = nil
        lastSurfacePose = .rest
        lastMouth = .rest
        modelStatus = .hidden
    }

    private func loadModel(into root: Entity) {
        guard Bundle.main.url(forResource: "PufferRuntime", withExtension: "usdz") != nil else {
            modelStatus = .unavailable
            log.error("Bundled PufferRuntime.usdz is missing")
            return
        }

        modelStatus = .loading
        modelLoad = Task { [weak self] in
            do {
                let model = try await Entity(named: "PufferRuntime", in: .main)
                guard let self, !Task.isCancelled, self.modelRoot === root else { return }
                try self.frame(model, under: root)
                let belly = try await Self.prepareSurface(named: "Belly", in: model)
                let body = try await Self.prepareSurface(named: "Body", in: model)
                guard !Task.isCancelled, self.modelRoot === root else { return }
                let bellyBounds = belly.reduce(into: BoundingBox.empty) { bounds, surface in
                    bounds.formUnion(surface.visualBounds(relativeTo: root))
                }
                guard bellyBounds.extents.x.isFinite, bellyBounds.extents.x > 0 else {
                    throw ModelError.missingSurface("Belly")
                }
                self.modelLoad = nil
                self.authoredRoot = model
                self.bodySurfaces = Set(body.map(ObjectIdentifier.init))
                self.bellyRegion = BellyRegion(surfaces: Set(belly.map(ObjectIdentifier.init)), bounds: bellyBounds)
                do {
                    for entity in belly {
                        self.posingSurfaces.append(try PufferSurfacePose(entity: entity, kind: .belly))
                    }
                    for entity in body {
                        self.posingSurfaces.append(try PufferSurfacePose(entity: entity, kind: .body))
                    }
                } catch {
                    self.log.warning(
                        "Some pufferfish deformations are unavailable: \(error.localizedDescription, privacy: .public)")
                }
                self.modelStatus = .ready
            } catch {
                guard let self, !Task.isCancelled, self.modelRoot === root else { return }
                self.modelLoad = nil
                self.modelStatus = root.children.isEmpty ? .unavailable : .pettingUnavailable
                self.log.error("Could not prepare pufferfish: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func frame(_ model: Entity, under root: Entity) throws {
        let framing = Entity()
        // The authored model faces +X. Measure its size facing the camera, then turn it slightly at rest.
        let front = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        framing.orientation = front
        framing.addChild(model)
        let bounds = framing.visualBounds(relativeTo: nil)
        let extent = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
        guard extent.isFinite, extent > 0 else { throw ModelError.missingBounds }

        let scale = Self.modelExtent / extent
        framing.scale = SIMD3(repeating: scale)
        let restingTurn = simd_quatf(angle: Self.restingYaw, axis: [0, 1, 0])
        framing.orientation = restingTurn * front
        framing.position = restingTurn.act(-bounds.center * scale)
        root.addChild(framing)
    }

    private static func prepareSurface(named name: String, in model: Entity) async throws -> [Entity] {
        guard let surface = model.findEntity(named: name) else { throw ModelError.missingSurface(name) }
        var unvisited = [surface]
        var prepared: [Entity] = []
        while let entity = unvisited.popLast() {
            unvisited.append(contentsOf: entity.children)
            guard let mesh = entity.components[ModelComponent.self]?.mesh else { continue }
            let shape = try await ShapeResource.generateStaticMesh(from: mesh)
            try Task.checkCancellation()
            entity.components.set(CollisionComponent(shapes: [shape]))
            prepared.append(entity)
        }
        guard !prepared.isEmpty else { throw ModelError.missingSurface(name) }
        return prepared
    }

    func isOnBelly(atWindowPoint windowPoint: CGPoint) -> Bool {
        bellyHitHorizontal(atWindowPoint: windowPoint) != nil
    }

    func bellyHitHorizontal(atWindowPoint windowPoint: CGPoint) -> Double? {
        route(at:panel.convertPoint(toScreen:windowPoint)) ? hit(atWindowPoint: windowPoint).belly : nil
    }

    func bellyEvidence(atWindowPoint windowPoint: CGPoint) -> (horizontal:Double, point:SIMD3<Float>?)? {
        var p:SIMD3<Float>?
        guard route(at:panel.convertPoint(toScreen:windowPoint)),
              let horizontal=hit(atWindowPoint:windowPoint,bellyPoint:&p).belly else{return nil}
        return (horizontal,p)
    }
    // The authored Body/Belly material islands meet on the same physical skin. A
    // pre-existing pressed belly gesture keeps its original material classification
    // where the new dent brings the neighbouring Body exactly in front of it.
    // It cannot acquire on blank pixels, an eye, a fin or a foreign window; raw
    // sensing and its stricter original entry tests do not use this helper.
    func localBellyEvidence(_ p:CGPoint, continuing:Bool)->(horizontal:Double,point:SIMD3<Float>?)? {
        if let h=bellyEvidence(atWindowPoint:p){return h}
        guard continuing,let compactScene,route(at:panel.convertPoint(toScreen:p),fresh:true) else{return nil}
        var pos:SIMD3<Float>?
        let local=compactScene.view.convert(p,from:nil)
        guard compactScene.hit(local) == .other,
              let h=compactScene.hit(local,bellyPoint:&pos,withoutSkin:true).belly else{return nil}
        return (h,pos)
    }
    func hit(atWindowPoint windowPoint: CGPoint) -> PetSurfaceHit {
        var unused:SIMD3<Float>?
        return hit(atWindowPoint:windowPoint,bellyPoint:&unused)
    }
    private func hit(atWindowPoint windowPoint: CGPoint,bellyPoint:inout SIMD3<Float>?) -> PetSurfaceHit {
        bellyPoint=nil
        guard panel.isVisible, modelStatus == .ready else { return .empty }
        if let compactScene {let found=compactScene.hit(compactScene.view.convert(windowPoint, from: nil),bellyPoint:&bellyPoint);return found.eye != nil && !eyeAcquisitionAllowed ? .other : found}
        guard let contentView = panel.contentView, let sceneContent, let authoredRoot, let modelRoot, let bellyRegion
        else { return .empty }
        let point = contentView.convert(windowPoint, from: nil), bounds = contentView.bounds
        guard bounds.contains(point) else { return .empty }
        let scenePoint = CGPoint(x: (point.x-bounds.minX)*PufferView.renderScale,
                                 y: (bounds.maxY-point.y)*PufferView.renderScale)
        guard let surface = sceneContent.hitTest(point:scenePoint,in:.local,query:.nearest).first else { return .empty }
        let id = ObjectIdentifier(surface.entity)
        if bellyRegion.surfaces.contains(id) {
            bellyPoint=authoredRoot.convert(position:surface.position,from:nil)
            let x = modelRoot.convert(position: surface.position, from:nil).x
            return .belly(Double(min(max((x-bellyRegion.bounds.center.x)/(bellyRegion.bounds.extents.x*0.5),-1),1)))
        }
        if bodySurfaces.contains(id) {
            let p = authoredRoot.convert(position: surface.position, from: nil)
            bellyPoint=p
            let eye = authoredRoot.convert(position: PufferView.cameraPosition, from: nil)
            let original=PetSurfaceHit.body(p, canSeeFront: eye.x > p.x, gaze:Float(lastSurfacePose.gaze), closure:Float(lastSurfacePose.eyelidClosure), look:lastLook, eyeEligible:fallbackEyesReady && eyeAcquisitionAllowed)
            guard original == .other else{return original}
            // The reference collision is static. Don't arm a native fin aperture while the
            // alternate renderer is deflecting that fin significantly.
            if abs(lastSurfacePose.finDeflection)<0.08,abs(lastPlay.left)+abs(lastPlay.right)<0.08,
               let side=FinHighFiveSurface.side(at:p,camera:eye){return .fin(side)}
            return eye.x>p.x && NoseTeasePatch.contains(p) ? .snout:.other
        }
        return .other
    }

    private var defaultOrigin: CGPoint? {
        guard let limits = travelLimits else { return nil }
        let initial = CGPoint(x: limits.maxX - 24, y: limits.minY + 48)
        return DesktopMotion.clamped(initial, to: limits)
    }

    private func place() {
        if let defaultOrigin { move(to: defaultOrigin) }
    }

    /// Only the untouched, initial launch position is eligible. Never equate
    /// an uncertain compositor frame or a partially clear forehead with a block.
    enum LaunchPlacement { case pending, keep, place(CGPoint) }

    func launchPlacement() -> LaunchPlacement {
        guard origin == defaultOrigin, let limits = travelLimits else { return .keep }
        guard let obstacles = PetWindowOwnership.recoveryObstacles(render:panel,grip:gripPanel)
        else { return .pending }
        guard obstacles.contains(where: { $0.intersects(panel.frame) }) else { return .keep }
        switch checkDisplayedCrown(requireAll:true) {
        case .usable: return .keep
        case .uncertain: return .pending
        case .covered(let crown):
            guard let target = PetRecoveryPlan.origin(from:origin,limits:limits,crown:crown,above:obstacles)
            else { return .keep }
            return .place(target)
        }
    }

    func move(to point: CGPoint) {
        if origin != point {
            let t=ProcessInfo.processInfo.systemUptime
            recentMovedFrames.removeAll{t-$0.0>0.09}
            if recentMovedFrames.count>=8 {recentMovedFrames.removeFirst()}
            recentMovedFrames.append((t,panel.frame))
            panel.setFrameOrigin(point)
        }
    }

    func setDragHandler(_ receiving: ((TouchSnapshot, CGPoint?) -> Void)?) {
        dragSurface.resetDrag();cancelEye()
        dragSurface.rawHeadOnly = false
        dragSurface.receiving = receiving
        dragSurface.isHidden = receiving == nil
        if receiving == nil {gripPanel?.orderOut(nil);gripPanel=nil}
        refreshPointerRouting()
    }

    /// The visible-mesh grip can own native presses in either input mode.
    /// Non-click forehead and belly strokes stay on the existing raw input source.
    func setBackgroundGrip() {
        dragSurface.resetDrag();cancelEye()
        dragSurface.receiving = nil
        dragSurface.rawHeadOnly = true
        dragSurface.isHidden = false
        refreshPointerRouting()
    }

    func setHeadHandler(_ receiver: @escaping (NSEvent.EventType, CGPoint) -> Void) { dragSurface.headEvent = receiver }
    func cancelPointerSequence() { dragSurface.resetDrag();cancelEye();refreshPointerRouting() }

    func refreshPointerRouting(at point: CGPoint? = nil, currentProof: PointerEvidence? = nil) {
        guard !fullyPassThrough, panel.isVisible, modelStatus == .ready else {
            if gripPanel?.isVisible == true {gripPanel?.orderOut(nil)}
            return
        }
        dragSurface.auditAnchor()
        if dragSurface.holdsEye {dragSurface.verifyEye(at:playPointer)}
        if dragSurface.holdsFin {dragSurface.verifyFin(at:playPointer)}
        guard !dragSurface.ownsSequence else {return} // initiating panel keeps tracking through mouseUp
        guard NSEvent.pressedMouseButtons==0 else {if gripPanel?.isVisible==true{gripPanel?.orderOut(nil)};return}
        let p=point ?? panel.convertPoint(fromScreen:playPointer)
        // A synchronous refresh may follow one exact point proof taken in this same
        // application callback. Reuse it only before the existing ten-ms route horizon,
        // with an unchanged presented frame and point. Every press/release, raw input,
        // new aperture position and post-pose earned beat still owns its normal recheck.
        var borrowedProof = false
        func currentPointVisible() -> Bool {
            if let v=currentProof,v.route.frame==panel.frame,v.local==p,
               ProcessInfo.processInfo.systemUptime-v.verifiedAt < 0.010,
               let aperture=gripPanel,aperture.isVisible,
               CGPoint(x:aperture.frame.midX,y:aperture.frame.midY) == panel.convertPoint(toScreen:p) {
                borrowedProof=true;return true
            }
            return route(at:panel.convertPoint(toScreen:p))
        }
        func same(_ pt:CGPoint)->Bool {
            if let scene=compactScene {
                var unused:SIMD3<Float>?
                return scene.hit(scene.view.convert(pt,from:nil),bellyPoint:&unused,anySurface:true) != .empty
            }
            return self.hit(atWindowPoint:pt) != .empty
        }
        // Establish a native receiver on any visible mesh point, not only a
        // patch large enough to admit a symmetric rectangle around the cursor.
        let center = panel.convertPoint(toScreen:p)
        guard let rect = PetGripAperture.frame(at: center, hits: { sample in
            if sample == center { return same(p) && currentPointVisible() }
            return same(CGPoint(x: p.x + (sample.x-center.x), y: p.y + (sample.y-center.y)))
        }) else {
            if gripPanel?.isVisible == true {gripPanel?.orderOut(nil)}
            return
        }
        // Never enlarge or reposition an aperture using the borrowed point proof.
        if borrowedProof,gripPanel?.frame != rect,!route(at:center,fresh:true) {
            if gripPanel?.isVisible==true {gripPanel?.orderOut(nil)};return
        }
        let h:GripInputPanel
        if let gripPanel { h=gripPanel } else {
            h=GripInputPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            h.title="PuffPuff Input";h.isReleasedWhenClosed=false;h.isOpaque=false;h.hasShadow=false
            h.backgroundColor=NSColor(white:0.5,alpha:0.008);h.level=panel.level;h.hidesOnDeactivate=false
            h.becomesKeyOnlyIfNeeded=true
            let v=GripInputView(frame:CGRect(origin:.zero,size:rect.size))
            v.input={ [weak self] type,screen,count in self?.dragSurface.dispatch(type,screen:screen,count:count) }
            h.contentView=v;gripPanel=h
        }
        if h.frame != rect {h.setFrame(rect,display:false)}
        if !h.isVisible {h.order(.above,relativeTo:panel.windowNumber)}
    }

    func placeDragged(_ candidate: CGPoint, pointer: CGPoint, final: Bool) -> CGPoint {
        let screens = NSScreen.screens.map { PetDragScreen(frame:$0.frame,usable:$0.visibleFrame) }
        let target = PetDragScreen.place(candidate,size:panel.frame.size,pointer:pointer,screens:screens,final:final)
        move(to:target)
        return target
    }

    func applyPose(_ pose: PetPose, heading: Double = 0, hoverX: Double = 0, mouth: MouthPose = .rest, modelScale: Double = 1, exhale: ExhaleBodyFrame = .neutral, eyeLook:SIMD2<Float> = .zero, play:PetPlayFrame = .rest) {
        if let compactScene {
            compactScene.apply(pose, heading: heading, hoverX: hoverX, mouth: mouth, modelScale: modelScale, exhale: exhale, eyeLook:eyeLook,play:play)
            return
        }
        guard let modelRoot else { return }
        fallbackEyesReady = modelScale <= 1.025 && abs(exhale.somersault)<0.001
        let lean = Float(pose.lean)
        let depth = Float(pose.bellyCompression)
        let gaze = Float(pose.gaze)
        let attention = Float(pose.attention)
        let roll = simd_quatf(angle: -.pi / 24 * lean + play.roll, axis: [0, 0, 1])
        let turn = simd_quatf(angle: Float(heading) + .pi / 20 * gaze, axis: [0, 1, 0])
        let pitch = simd_quatf(angle: .pi / 38 * depth + exhale.pitch, axis: [1, 0, 0])
        modelRoot.orientation = roll * turn * pitch
        if exhale.somersault != 0 {modelRoot.orientation *= exhale.localTurn(restingYaw: Self.restingYaw)}
        modelRoot.scale = exhale.axes * SIMD3(repeating: Float(modelScale) * (1 + Float(pose.breathing) * 0.011))
        // Translate the same root as the visible meshes AND their nearest-surface collisions.
        // The transparent panel and its screen-space anchor do not chase this small idle movement.
        modelRoot.position = [Float(hoverX) + exhale.lateral + 0.006 * lean, 0.002 * attention + exhale.height + exhale.railLift, -0.007 * depth] + play.shift
        if let anchor=play.tickle.anchor,play.tickle.anchorWeight>0,let authoredRoot {
            let p=authoredRoot.convert(position:anchor,to:modelRoot)
            modelRoot.position += play.tickle.anchorShift(p,rollAngle:-.pi/24*lean+play.roll,turn:turn,
                pitchAngle:.pi/38*depth+exhale.pitch,visible:modelRoot.orientation,scale:modelRoot.scale,
                position:modelRoot.position,cameraZ:PufferView.cameraPosition.z)
        }
        let bodyChanged =
            pose.gaze != lastSurfacePose.gaze || pose.finDeflection != lastSurfacePose.finDeflection
            || pose.eyelidClosure != lastSurfacePose.eyelidClosure || pose.cheekPuff != lastSurfacePose.cheekPuff
            || mouth != lastMouth || eyeLook != lastLook || play.left != lastPlay.left || play.right != lastPlay.right
        let bellyChanged = pose.bellyCompression != lastSurfacePose.bellyCompression || play.belly.skew != lastPlay.belly.skew
        guard bodyChanged || bellyChanged else { return }
        for surface in posingSurfaces where (surface.kind == .body ? bodyChanged : bellyChanged) {
            surface.apply(pose, mouth: mouth, eyeLook:eyeLook,play:play)
        }
        lastPlay=play
        lastLook=eyeLook
        lastSurfacePose = pose
        lastMouth = mouth
    }
}


