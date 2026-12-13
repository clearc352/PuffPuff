import AppKit
import AVFoundation

/// Silent, local model films. The settings popover has no reference to a
/// recognizer, haptic performer, app controller or current cooldown.
@MainActor final class PetInteractionGuide: NSViewController {
    typealias Story = GuideStoryboard
    let routes = NSSegmentedControl(labels: Story.Route.menu.map(\.title), trackingMode: .selectOne,
                                    target:nil, action:nil)
    let action = NSButton(title:"播放演示",target:nil,action:nil)
    let scene = GuideScene()
    private let raw: Bool
    private let status = NSTextField(labelWithString:"")
    private let caption = NSTextField(labelWithString:"")
    private let tip = NSTextField(labelWithString:"")
    private let hint = NSTextField(labelWithString:"")
    private var clock: Task<Void,Never>?
    private var step = 0
    private var stepOnly = false
    private(set) var playing = false
    var route: Story.Route {
        Story.Route.menu.indices.contains(routes.selectedSegment) ?
            Story.Route.menu[routes.selectedSegment] : .forehead
    }
    private let reduceMotion: () -> Bool

    init(raw:Bool,reduceMotion:@escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.raw=raw
        self.reduceMotion=reduceMotion
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { nil }

    override func loadView() {
        let panel=SettingsPaper(frame:.init(x:0,y:0,width:396,height:432))
        view=panel
        let title=NSTextField(labelWithString:"互动图鉴")
        title.font = .systemFont(ofSize:16,weight:.semibold)
        title.textColor = SettingsInk.text
        routes.segmentStyle = .rounded
        routes.selectedSegment=0
        routes.target=self
        routes.action = #selector(changeRoute)
        routes.setAccessibilityLabel("选择抚摸演示")
        routes.setAccessibilityIdentifier("PuffPuff.Guide.route")
        let heading=NSStackView(views:[title,NSView(),routes])
        heading.alignment = .centerY
        scene.isBordered=false
        scene.wantsLayer=true
        scene.imagePosition = .imageOnly
        for button in [scene,action] as [NSButton] {
            button.target=self
            button.action = #selector(play)
        }
        action.bezelStyle = .rounded
        action.setAccessibilityIdentifier("PuffPuff.Guide.play")
        scene.setAccessibilityIdentifier("PuffPuff.Guide.fish")
        status.font = .systemFont(ofSize:14,weight:.semibold)
        status.textColor = SettingsInk.text
        for field in [caption,tip,hint] {
            field.font = .systemFont(ofSize:12)
            field.textColor = SettingsInk.secondary
        }
        let lines=NSStackView(views:[status,caption])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing=4
        let controls=NSStackView(views:[lines,NSView(),action])
        controls.alignment = .centerY
        let separator=NSBox()
        separator.boxType = .separator
        let notes=NSStackView(views:[tip,hint])
        notes.orientation = .vertical
        notes.alignment = .leading
        notes.spacing=5
        let stack=NSStackView(views:[heading,scene,controls,separator,notes])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing=13
        panel.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints=false
        for child in stack.arrangedSubviews {child.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true}
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo:panel.leadingAnchor,constant:18),
            stack.trailingAnchor.constraint(equalTo:panel.trailingAnchor,constant:-18),
            stack.topAnchor.constraint(equalTo:panel.topAnchor,constant:17),
            scene.heightAnchor.constraint(equalToConstant:216),
            action.widthAnchor.constraint(greaterThanOrEqualToConstant:82)
        ])
        changeRoute()
        panel.layoutSubtreeIfNeeded()
        panel.setFrameSize(.init(width:396,height:ceil(stack.fittingSize.height)+34))
        preferredContentSize=panel.frame.size
    }

    override func viewWillDisappear() {
        stop()
        scene.purgeArtwork()
        super.viewWillDisappear()
    }

    @objc func changeRoute() {
        stop()
        let head=route == .forehead
        tip.stringValue = raw ?
            "打开后台抚摸，指针停在\(head ? "额头" : "肚皮或下脸颊")，单指轻揉，不按下。" :
            "普通版只演示手势，不监听触控板上的抚摸。"
        hint.stringValue = head ?
            "实际会随机呼气或后空翻。图鉴不消耗彩蛋，也不会震动。" :
            "三道水纹后继续揉，才会翻肚。演示不计进度，也不会震动。"
        stepOnly = !scene.available(route)
        show(at:0)
    }

    func stop() {
        clock?.cancel()
        clock=nil
        scene.stopMovie()
        playing=false
        step=0
    }

    @objc func play() {
        if reduceMotion() || stepOnly {
            if playing {stop()}
            let stops=Story.stops(route)
            step=(step+1)%stops.count
            show(at:stops[step])
            return
        }
        stop()
        playing=true
        show(at:0)
        guard scene.startMovie(route) else {useSteps();return}
        let start=ProcessInfo.processInfo.systemUptime
        // AVPlayerLayer presents the 60 Hz frames directly. Sample media time
        // here only for captions; no bitmap copying or second pose renderer.
        clock=Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(20))} catch {return}
                guard let self,!Task.isCancelled,self.playing else{return}
                if self.reduceMotion() {self.changeRoute();return}
                let end=Story.duration(self.route)
                guard let t=self.scene.movieTime(),
                      ProcessInfo.processInfo.systemUptime-start < end+5 else {self.useSteps();return}
                if t >= end - 0.001 {
                    self.stop()
                    self.show(at:end)
                    return
                }
                self.show(at:t)
            }
        }
    }

    private func useSteps() {
        stop()
        stepOnly=true
        show(at:0)
    }

    func show(at t:Double) {
        let end=Story.duration(route)
        scene.display(min(t,end),route:route)
        let title:String, text:String
        if route == .forehead {
            switch t {
            case end...:
                title="摸头结束，休息一下"
                text="额头彩蛋有 45 秒冷却。"
            case route.release...:
                title="抬手，来个后空翻！"
                text="爱心满了再抬手，看看它的反应。"
            case (322.0 / Story.fps)...:
                title="爱心满了，抬起手指"
                text="彩蛋已经准备好。"
            case (49.0 / Story.fps)...:
                title="沿着额头轻轻来回摸"
                text="有效轻揉约 4.5 秒，爱心逐渐填满。"
            case 0.0001...:
                title="在额头落指，轻轻往回摸"
                text="出现空心爱心，就摸对位置了。"
            default:
                title="摸摸额头"
                text="跟着光点来回摸，爱心满了再抬手。"
            }
        } else {
            let lifted=route == .lift
            switch t {
            case end...:
                title=lifted ? "收回肚皮，轻轻摆正" : "笑完了，慢慢游回来"
                text=lifted ? "抬手会清空进度，不触发冷却。" : "肚皮彩蛋有 30 秒冷却。"
            case route.release... where lifted:
                title="抬起手指，慢慢回正"
                text="这次只有三道水纹，没有触发彩蛋。"
            case (route.release + 1.86)...:
                title="吐气、划鳍，轻轻回摆"
                text="等它摆正，下一次再来揉。"
            case route.release...:
                title="抬手，翻肚大笑！"
                text="有效轻揉约 3.2 秒，至少折返两次。"
            case (92.0 / Story.fps)...:
                title=lifted ? "三道水纹，仰身鼓肚" : "三道水纹，先别抬手"
                text=lifted ? "这时松手，它会慢慢回正。" : "继续来回揉到总计约 3.2 秒。"
            default:
                title=t > 0 ? "跟着光点，轻轻来回揉" : "揉揉肚皮"
                text=lifted ? "出现三道水纹后，提前抬手。" : "单指 → ← →，连续轻揉约 3.2 秒。"
            }
        }
        let button=(reduceMotion() || stepOnly) ? (t>=end ? "回到开头":"下一步") :
            (playing ? "重新播放" : (t>0 ? "再看一次":"播放演示"))
        if action.title != button || status.stringValue != title || caption.stringValue != text {
            action.title=button
            status.stringValue=title
            caption.stringValue=text
            scene.setAccessibilityLabel(route.title+"，"+button)
            scene.setAccessibilityValue(title+"。"+text)
        }
    }
}

/// The button draws the water behind one transparent, already-rendered movie.
/// Only the current route's eight keyframes are used with Reduce Motion.
@MainActor final class GuideScene: NSButton {
    private typealias G=GuideStoryboard
    private var route=G.Route.forehead
    private var index=0
    private var art:NSImage?
    private var movie:AVPlayerLayer?
    private var showingMovie=false
    var artworkDirectory:URL? = Bundle.main.resourceURL
    private func resource(_ name:String,_ ext:String)->URL? {
        guard let url=artworkDirectory?.appendingPathComponent(name+"."+ext),
              FileManager.default.fileExists(atPath:url.path) else{return nil}
        return url
    }
    var hasPlayer:Bool {movie != nil}
    func available(_ route:GuideStoryboard.Route)->Bool {
        resource(route.resource,"mov") != nil
    }
    func startMovie(_ route:GuideStoryboard.Route)->Bool {
        stopMovie()
        guard let url=resource(route.resource,"mov"),
              let host=layer else{return false}
        let player=AVPlayer(url:url)
        player.isMuted=true
        player.allowsExternalPlayback=false
        player.preventsDisplaySleepDuringVideoPlayback=false
        player.actionAtItemEnd = .pause
        let film=AVPlayerLayer(player:player)
        film.isOpaque=false
        film.backgroundColor=NSColor.clear.cgColor
        film.videoGravity = .resizeAspect
        film.frame=bounds
        film.isHidden=true
        host.addSublayer(film)
        movie=film
        player.play()
        return true
    }
    func movieTime()->Double? {
        guard let film=movie,let player=film.player,player.status != .failed,
              player.currentItem?.status != .failed else{return nil}
        let t=player.currentTime().seconds
        if film.isReadyForDisplay && !showingMovie {
            showingMovie=true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            film.isHidden=false
            art=nil
            needsDisplay=true
            CATransaction.commit()
        }
        return t.isFinite && showingMovie ? t:0
    }
    func stopMovie() {
        guard let film=movie else{return}
        film.player?.pause()
        film.player?.replaceCurrentItem(with:nil)
        film.player=nil
        film.removeFromSuperlayer()
        movie=nil
        showingMovie=false
        needsDisplay=true
    }
    override func layout() {
        super.layout()
        if let film=movie,film.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            film.frame=bounds
            CATransaction.commit()
        }
    }
    func display(_ t:Double,route:GuideStoryboard.Route) {
        guard !showingMovie else{return}
        let next=G.poster(t,route:route)
        if route != self.route {art=nil}
        if route != self.route || index != next {
            self.route=route
            index=next
            needsDisplay=true
        }
    }
    func purgeArtwork() {art=nil}
    override var isFlipped:Bool {false}
    override func draw(_ dirtyRect:NSRect) {
        let b=bounds
        let box=NSBezierPath(roundedRect:b,xRadius:17,yRadius:17)
        SettingsInk.gradient(box,[SettingsInk.pair(0xD5F6F9,0x143F53),
                                  SettingsInk.pair(0xDCE8FF,0x38426D)],angle:20)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        box.addClip()
        for (x,y,d) in [(32.0,86.0,12.0),(50,105,5),(303,139,14),(286,163,6),(326,183,4),(70,42,6)] {
            let bubble=NSBezierPath(ovalIn:.init(x:x,y:y,width:d,height:d))
            NSColor.white.withAlphaComponent(0.15).setFill(); bubble.fill()
            NSColor.white.withAlphaComponent(0.58).setStroke(); bubble.stroke()
        }
        guard !showingMovie else{return}
        if art == nil {
            art=resource(route.posterResource,"png").flatMap(NSImage.init(contentsOf:))
        }
        NSGraphicsContext.current?.imageInterpolation = .high
        if let art {
            let tw=art.size.width/CGFloat(G.columns),th=art.size.height/CGFloat(G.rows)
            let cell=CGRect(x:CGFloat(index % G.columns)*tw,y:CGFloat(G.rows-1-index/G.columns)*th,width:tw,height:th)
            art.draw(in:b,from:cell,operation:.sourceOver,fraction:1)
        } else if let url=Bundle.main.url(forResource:"PuffPuffPortrait",withExtension:"png"),
                  let portrait=NSImage(contentsOf:url) {
            let h=145*portrait.size.height/portrait.size.width
            portrait.draw(in:.init(x:b.midX-72.5,y:b.midY-h/2,width:145,height:h))
        }
    }
}
