import AppKit

@MainActor private final class SettingsDocument: NSView { override var isFlipped: Bool { true } }

/// One native, modeless settings window. All persistent actions stay with the app's owner.
@MainActor final class PetSettingsWindow: NSWindowController, NSWindowDelegate {
    enum Section: Int, CaseIterable {
        case general, interaction, about
        var title: String { switch self { case .general:"桌面";case .interaction:"交互";case .about:"关于" } }
    }
    private let scroll = NSScrollView(), pageHost = SettingsDocument()
    private let reef = PearlReef(fish:true)
    private var choices: [SizeChoice] = []
    private var navigation: [SettingsNavButton] = []
    private var sheets: [NSView] = []
    private var diagnosticsWindow: NSWindow?
    private var pendingActivation: Task<Void, Never>?
    private var reopenAfter: ContinuousClock.Instant?
    private(set) var guide: NSPopover?
    private let diagnosticItems: [NSView]
    private let sizeAction: (PetDisplayScale) -> Void
    private(set) var selected: Section = .general
    static let rhythmKey = "PuffPuffMatchedEggRhythm"
    static func savedRhythm(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey:rhythmKey) == nil || defaults.bool(forKey:rhythmKey)
    }

    init(raw: Bool, status: NSTextField, visible: NSButton, background: NSSwitch, retry: NSButton,
         feedback: NSSwitch, rhythm: NSSwitch, bubble: NSSwitch? = nil, passThrough: NSSwitch, mood: NSTextField,
         diagnosticItems: [NSView], sizeAction: @escaping (PetDisplayScale) -> Void) {
        self.sizeAction = sizeAction
        self.diagnosticItems = diagnosticItems
        let w = NSWindow(contentRect:.init(x:0,y:0,width:608,height:462),
                         styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        super.init(window:w)
        w.title = "PuffPuff 设置";w.level = .normal;w.isReleasedWhenClosed=false;w.isRestorable=false
        w.delegate = self
        w.collectionBehavior = [.moveToActiveSpace, .auxiliary, .fullScreenAuxiliary]
        w.contentMinSize = .init(width:548,height:382)
        w.contentMaxSize = .init(width:860,height:720)
        w.setAccessibilityIdentifier("PuffPuff.Settings");w.center()
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.backgroundColor = SettingsInk.paper
        let root = SettingsPaper()
        w.contentView = root
        let mark = NSImageView()
        mark.image = Bundle.main.url(forResource:"PuffPuffSettings",withExtension:"png").flatMap(NSImage.init(contentsOf:))
        mark.imageScaling = .scaleProportionallyUpOrDown
        mark.setAccessibilityElement(false)
        let brand = Self.label("PuffPuff",size:21,weight:.bold)
        brand.font = SettingsInk.roundedFont(21,weight:.bold)
        let nav = NSStackView()
        nav.orientation = .horizontal; nav.alignment = .centerY; nav.spacing = 4
        for section in Section.allCases {
            let button = SettingsNavButton(title:section.title,target:self,action:#selector(changeSection(_:)))
            button.tag = section.rawValue;button.isBordered = false
            button.setButtonType(.toggle);button.setAccessibilityRole(.radioButton)
            button.setAccessibilityIdentifier("PuffPuff.Settings.section.\(section)")
            button.moveSelection = { [weak self] d in
                guard let self else {return}
                let i = max(0,min(Section.allCases.count-1,self.selected.rawValue+d))
                self.display(Section.allCases[i]);self.window?.makeFirstResponder(self.navigation[i])
            }
            nav.addArrangedSubview(button);navigation.append(button)
            button.widthAnchor.constraint(equalToConstant:81).isActive = true
            button.heightAnchor.constraint(equalToConstant:35).isActive = true
        }
        scroll.drawsBackground=false;scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true
        scroll.horizontalScrollElasticity = .none;scroll.documentView=pageHost
        for v in [mark,brand,nav,scroll] as [NSView] {root.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        pageHost.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant:41),mark.heightAnchor.constraint(equalTo:mark.widthAnchor),
            mark.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:22),mark.topAnchor.constraint(equalTo:root.topAnchor,constant:9),
            brand.leadingAnchor.constraint(equalTo:mark.trailingAnchor,constant:8),brand.centerYAnchor.constraint(equalTo:mark.centerYAnchor),
            nav.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-24),nav.centerYAnchor.constraint(equalTo:mark.centerYAnchor),
            scroll.leadingAnchor.constraint(equalTo:root.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:mark.bottomAnchor,constant:9),scroll.bottomAnchor.constraint(equalTo:root.bottomAnchor),
            pageHost.leadingAnchor.constraint(equalTo:scroll.contentView.leadingAnchor),pageHost.topAnchor.constraint(equalTo:scroll.contentView.topAnchor),
            pageHost.widthAnchor.constraint(equalTo:scroll.contentView.widthAnchor)
        ])
        let sizeTitle = Self.label("河豚大小",size:21,weight:.semibold)
        let plate = SizePlate()
        let scales = NSStackView();scales.orientation = .horizontal;scales.alignment = .centerY;scales.spacing = 1
        for scale in PetDisplayScale.allCases.reversed() {
            let button = SizeChoice(title:"\(scale.rawValue)%",target:self,action:#selector(changeSize(_:)))
            button.isBordered=false;button.setButtonType(.toggle);button.tag=scale.rawValue
            button.setAccessibilityRole(.radioButton)
            button.setAccessibilityIdentifier("PuffPuff.Settings.size.\(scale.rawValue)")
            button.setAccessibilityLabel("河豚大小 \(scale.rawValue)%")
            button.step = { [weak self,weak button] offset in
                guard let self,let button,let i = self.choices.firstIndex(of:button) else{return}
                let next = self.choices[max(0,min(self.choices.count-1,i+offset))]
                self.window?.makeFirstResponder(next)
                self.changeSize(next)
            }
            button.widthAnchor.constraint(equalToConstant:57).isActive=true
            button.heightAnchor.constraint(equalToConstant:32).isActive=true
            choices.append(button);scales.addArrangedSubview(button)
        }
        Self.pin(scales,in:plate,x:4,y:4)
        let headline = Self.column([sizeTitle,plate]);headline.spacing=17
        Self.leading(headline,in:reef,margin:25)
        reef.heightAnchor.constraint(equalToConstant:159).isActive = true
        visible.setAccessibilityIdentifier("PuffPuff.Settings.visible")
        let display = Self.group([
            Self.option(.eye,title:"桌面显示",detail:status,control:visible),
            Self.option(.cursor,title:"点击穿透",detail:Self.note("点击交给下方窗口，暂时停止与河豚互动。"),control:passThrough)
        ])
        let hint = Self.note("双击河豚，第二下按住拖动，就能移动它。")
        let symbol = NSImageView()
        symbol.image = TideGlyph.drag.template()
        symbol.contentTintColor = SettingsInk.secondary
        let move = Self.row([symbol,hint])
        let general = Self.page([reef,display,move])

        let session = SettingsGroup()
        let state = raw ? mood : Self.note("普通版支持点击和拖动，不监听后台触点。")
        let controls: NSView = raw ? Self.row([retry, background]) : NSView()
        let sessionRow = Self.option(.petting,title:raw ? "后台抚摸" : "鼠标互动",detail:state,control:controls)
        Self.pin(sessionRow,in:session,x:18,y:8)
        var rows = [
            Self.option(.pulse,title:"触控板反馈",detail:Self.note("开启后，支持触感的触控板会在抚摸时轻振。"),control:feedback),
            Self.option(.spark,title:"彩蛋节奏",detail:Self.note("触控板反馈开启时，轻振会跟随彩蛋动作。"),control:rhythm)
        ]
        if raw, let bubble {
            rows.append(Self.option(.bubble,title:"心情气泡",detail:Self.note("用爱心和水纹提示轻抚进度。"),control:bubble))
        }
        let diag = Self.link("交互诊断",image:.tools,target:self,action:#selector(showDiagnostics))
        diag.toolTip = "查看轻抚识别、测试触感，或仅预览彩蛋动画。"
        diag.setAccessibilityIdentifier("PuffPuff.Settings.diagnostics")
        let utilities = Self.row([])
        let help = Self.link("互动图鉴",image:.guide,target:self,action:#selector(showGuide(_:)))
        help.tag = raw ? 1 : 0
        help.setAccessibilityIdentifier("PuffPuff.Settings.guide")
        utilities.addArrangedSubview(help)
        let space = NSView()
        space.setContentHuggingPriority(.defaultLow,for:.horizontal)
        utilities.addArrangedSubview(space);utilities.addArrangedSubview(diag)
        let interaction = Self.page([session,Self.group(rows),utilities])

        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ k: String) -> String { (info[k] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未提供" }
        let build = "版本 \(value("CFBundleShortVersionString"))（\(value("CFBundleVersion"))）"
        let name = (info["CFBundleDisplayName"] as? String) ?? value("CFBundleName")
        let aboutHero = PearlReef(fish:true)
        aboutHero.heightAnchor.constraint(equalToConstant:159).isActive=true
        let artifact = Self.label(name,size:20,weight:.bold)
        artifact.font = SettingsInk.roundedFont(20,weight:.bold)
        artifact.lineBreakMode = .byTruncatingTail
        artifact.widthAnchor.constraint(lessThanOrEqualToConstant:260).isActive=true
        let version = Self.note((raw ? "后台触控版" : "普通版") + "   ·   " + build)
        Self.leading(Self.column([artifact,version]),in:aboutHero,margin:25)
        let license = Self.link("许可",image:.papers,target:self,action:#selector(showLicenses))
        let privacy = Self.option(.hand,title:"本机互动",detail:Self.note(raw ?
            "隐藏河豚或系统睡眠时暂停后台监听。" : "仅使用系统输入，不包含后台触控框架。"),control:NSView())
        let credit = Self.option(.papers,title:raw ? "开源致谢" : "图形与界面",detail:Self.note(raw ?
            "OpenMultitouchSupport 4.0.0、Swift Async Algorithms 和 Swift Collections。" :
            "使用 AppKit、SceneKit 与 RealityKit。"),control:raw ? license : NSView())
        sheets = [general,interaction,Self.page([aboutHero,Self.group([privacy,credit])])]
        reflect(size:.standard)
        self.display(.general)
    }
    required init?(coder:NSCoder){fatalError("init(coder:) unavailable")}

    /// Only a direct Settings request can raise this window. Accessory app
    /// activation is asynchronous and can be declined by the foreground app.
    func present() {
        pendingActivation?.cancel()
        pendingActivation = nil
        // An order-out and order-in in the same display transaction can leave
        // AppKit reporting a visible window that WindowServer has taken offscreen.
        // Only an immediate re-open waits; ordinary menu actions remain synchronous.
        if let deadline = reopenAfter, deadline > .now {
            pendingActivation = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard !Task.isCancelled else { return }
                self?.bringForward()
            }
            return
        }
        bringForward()
    }

    private func bringForward() {
        reopenAfter = nil
        guard let w = window else { return }
        if w.isMiniaturized { w.deminiaturize(nil) }
        // Order just Settings above other windows at the pet's level, then
        // request keyboard focus with a real, visible key-window candidate.
        w.level = .floating
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        if !NSApp.isActive { NSApp.activate() }

        // Even if activation never arrives there must be no pinned window.
        // This one-shot fallback can only lower it, never re-focus it.
        guard !NSApp.isActive || !w.isKeyWindow else { return }
        pendingActivation = Task { @MainActor [weak w] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard let w, !Task.isCancelled, !NSApp.isActive || !w.isKeyWindow else { return }
            w.level = .normal
        }
    }

    private func endPresentation() {
        pendingActivation?.cancel()
        pendingActivation = nil
        window?.level = .normal
    }

    func windowDidResignKey(_ notification: Notification) { endPresentation() }
    func windowWillMiniaturize(_ notification: Notification) { endPresentation() }
    func windowWillClose(_ notification: Notification) {
        endPresentation()
        reopenAfter = .now + .milliseconds(24)
    }

    private static func label(_ text:String,size:CGFloat,weight:NSFont.Weight = .regular)->NSTextField {
        let v=NSTextField(labelWithString:text)
        v.font = .systemFont(ofSize:size,weight:weight);v.textColor=SettingsInk.text
        return v
    }
    private static func note(_ text:String)->NSTextField {
        let v=NSTextField(wrappingLabelWithString:text)
        v.font = .systemFont(ofSize:12);v.textColor=SettingsInk.secondary
        v.preferredMaxLayoutWidth=405
        return v
    }
    private static func link(_ title:String,image:TideGlyph,target:AnyObject,action:Selector)->NSButton {
        let v=NSButton(title:title,target:target,action:action)
        v.isBordered=false;v.image=image.template()
        v.imagePosition = .imageLeading;v.imageHugsTitle=true
        v.contentTintColor=SettingsInk.accent
        v.font = .systemFont(ofSize:12.5,weight:.medium)
        v.heightAnchor.constraint(greaterThanOrEqualToConstant:27).isActive=true
        return v
    }
    private static func row(_ views:[NSView])->NSStackView {
        let v=NSStackView(views:views);v.orientation = .horizontal;v.alignment = .centerY;v.spacing=8
        return v
    }
    private static func column(_ views:[NSView])->NSStackView {
        let v=NSStackView(views:views);v.orientation = .vertical;v.alignment = .leading;v.spacing=8
        return v
    }
    private static func pin(_ child:NSView,in parent:NSView,x:CGFloat,y:CGFloat) {
        parent.addSubview(child);child.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo:parent.leadingAnchor,constant:x),
            child.trailingAnchor.constraint(equalTo:parent.trailingAnchor,constant:-x),
            child.topAnchor.constraint(equalTo:parent.topAnchor,constant:y),
            child.bottomAnchor.constraint(equalTo:parent.bottomAnchor,constant:-y)
        ])
    }
    private static func leading(_ view:NSView,in parent:NSView,margin:CGFloat) {
        parent.addSubview(view);view.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo:parent.leadingAnchor,constant:margin),
                                     view.centerYAnchor.constraint(equalTo:parent.centerYAnchor)])
    }
    private static func option(_ icon:TideGlyph,title:String,detail:NSTextField,control:NSView)->NSView {
        let label = Self.label(title,size:14,weight:.semibold)
        detail.font = .systemFont(ofSize:12);detail.textColor=SettingsInk.secondary
        detail.cell?.wraps=true;detail.cell?.isScrollable=false;detail.lineBreakMode = .byWordWrapping
        detail.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        detail.setContentHuggingPriority(.defaultLow,for:.horizontal)
        let pair = column([label,detail]);pair.spacing=4
        let line = NSView(),badge = TideIcon(icon)
        for view in [badge,pair,control] as [NSView] {
            line.addSubview(view);view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo:line.leadingAnchor),
            badge.centerYAnchor.constraint(equalTo:line.centerYAnchor),
            control.trailingAnchor.constraint(equalTo:line.trailingAnchor),
            control.centerYAnchor.constraint(equalTo:line.centerYAnchor),
            pair.centerYAnchor.constraint(equalTo:line.centerYAnchor),
            pair.leadingAnchor.constraint(equalTo:badge.trailingAnchor,constant:13),
            pair.trailingAnchor.constraint(equalTo:control.leadingAnchor,constant:-14),
            pair.topAnchor.constraint(greaterThanOrEqualTo:line.topAnchor,constant:7),
        ])
        if type(of:control) == NSView.self {
            control.widthAnchor.constraint(equalToConstant:0).isActive=true
            control.heightAnchor.constraint(equalToConstant:0).isActive=true
        }
        if let stack = control as? NSStackView { stack.setHuggingPriority(.required,for:.horizontal) }
        pair.setHuggingPriority(.defaultLow,for:.horizontal)
        control.setContentCompressionResistancePriority(.required,for:.horizontal)
        control.setContentHuggingPriority(.required,for:.horizontal)
        detail.widthAnchor.constraint(equalTo:pair.widthAnchor).isActive=true
        line.heightAnchor.constraint(greaterThanOrEqualToConstant:65).isActive=true
        return line
    }
    private static func group(_ rows:[NSView])->NSView {
        let box = SettingsGroup(), list = column([]);list.spacing=0
        for row in rows {
            if !list.arrangedSubviews.isEmpty {
                let separator=NSBox();separator.boxType = .separator
                list.addArrangedSubview(separator)
                separator.widthAnchor.constraint(equalTo:list.widthAnchor).isActive=true
            }
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo:list.widthAnchor).isActive=true
        }
        pin(list,in:box,x:18,y:4)
        return box
    }
    private static func page(_ views:[NSView])->NSView {
        let page = column(views);page.spacing=15
        for child in views { child.widthAnchor.constraint(equalTo:page.widthAnchor).isActive=true }
        return page
    }
    @objc private func changeSection(_ sender:NSButton) {
        if let section=Section(rawValue:sender.tag) {display(section)}
    }
    func display(_ section:Section) {
        guide?.close()
        for page in pageHost.subviews {page.removeFromSuperview()}
        Self.pin(sheets[section.rawValue],in:pageHost,x:24,y:12)
        selected=section
        for (i,button) in navigation.enumerated() {button.current=i==section.rawValue}
        pageHost.layoutSubtreeIfNeeded();pageHost.scroll(.zero);window?.recalculateKeyViewLoop()
    }
    @objc private func changeSize(_ sender:SizeChoice) {
        guard let scale = PetDisplayScale(rawValue:sender.tag) else {return}
        reflect(size:scale)
        sizeAction(scale)
    }
    func reflect(size:PetDisplayScale) {
        for choice in choices {
            let state: NSControl.StateValue = choice.tag == size.rawValue ? .on : .off
            if choice.state != state {choice.state = state;choice.needsDisplay = true}
        }
        reef.scale = size
    }

    @objc private func showGuide(_ sender:NSButton) {
        if let guide, guide.isShown {guide.close();return}
        let pop = NSPopover(); pop.behavior = .transient
        let controller=PetInteractionGuide(raw:sender.tag == 1)
        controller.loadViewIfNeeded()
        pop.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        pop.contentViewController=controller
        guide=pop;pop.show(relativeTo:sender.bounds,of:sender,preferredEdge:.maxY)
    }

    var bubbleExclusions:[CGRect] {
        [window,diagnosticsWindow].compactMap{$0}.filter{$0.isVisible && !$0.isMiniaturized}.map(\.frame)
    }
    @objc func showDiagnostics() {
        if diagnosticsWindow==nil {
            let w=NSWindow(contentRect:.init(x:0,y:0,width:545,height:394),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            w.title="PuffPuff · 交互诊断";w.isReleasedWhenClosed=false;w.contentMinSize = .init(width:510,height:350)
            let dv=Self.column(diagnosticItems);dv.spacing=7;let container=NSView();w.contentView=container
            container.addSubview(dv);dv.translatesAutoresizingMaskIntoConstraints=false
            NSLayoutConstraint.activate([dv.leadingAnchor.constraint(equalTo:container.leadingAnchor,constant:20),dv.topAnchor.constraint(equalTo:container.topAnchor,constant:16),dv.trailingAnchor.constraint(equalTo:container.trailingAnchor,constant:-20)])
            diagnosticsWindow=w
        }
        guard let dw=diagnosticsWindow else{return}
        if !dw.isVisible,let w=window {dw.setFrameTopLeftPoint(.init(x:w.frame.minX+50,y:w.frame.maxY-46))}
        dw.makeKeyAndOrderFront(nil)
    }
    @objc private func showLicenses() {
        guard let url=Bundle.main.url(forResource:"ThirdPartyNotices",withExtension:"txt"),let text=try? String(contentsOf:url,encoding:.utf8),let window else{return}
        let scroll=NSScrollView(frame:.init(x:0,y:0,width:420,height:225));let tv=NSTextView(frame:scroll.bounds)
        tv.isEditable=false;tv.string=text;tv.font = .systemFont(ofSize:11);tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView=true;scroll.documentView=tv;scroll.hasVerticalScroller=true
        let a=NSAlert();a.messageText="本地开源许可";a.accessoryView=scroll;a.addButton(withTitle:"完成");a.beginSheetModal(for:window)
    }
}
