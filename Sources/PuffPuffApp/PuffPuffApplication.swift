import AppKit
import PuffPuffInteraction
import os

@MainActor
public func launchPuffPuff(rawInput: (any RawTouchInput)? = nil) {
    let app = NSApplication.shared
    let delegate = PuffPuffApplication(rawInput: rawInput)
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

@MainActor
private final class PuffPuffApplication: NSObject, NSApplicationDelegate {
    private enum Mode: String {
        case raw = "Background Trackpad"
    }

    private let log = Logger(subsystem: "local.puffpuff", category: "Petting")
    private let rawInput: (any RawTouchInput)?
    private let now: () -> TimeInterval
    private let preview: PettingWindow
    private let displayPreferences: UserDefaults
    private var backgroundIntent: BackgroundPettingIntent
    private let competingRawTrial: @MainActor () -> Bool
    private let sizeMenu = NSMenu(title: "宠物尺寸")
    private var session = PettingSession()
    private var happiness = HeadPettingSession(crescendo: true, revealOnLift: true)
    private var bellyPlay=BellySquishSession(), nosePlay=NoseTeaseSession()
    private var bellyID:Int?, bellyFenced=false, playFoundation:PetPose?
    private var bellyTickle=BellyTickleSession(revealOnLift: true)
    private var bellyBeats=BellyComfortBeats()
    private var bellyEdge=BellyEdgeContact()
    private var shownPlay=PetPlayFrame.rest
    private func invalidatePlay(preservingEye:Bool=false) {
        bellyTickle.interrupt();bellyEdge.reset();bellyBeats.reset()
        bellyWaves.suspend()
        if rubBubble.visibleCue?.kind == .bellyWaves {rubBubble.hide()}
        if !preservingEye {preview.cancelEye()}
        bellyPlay.cancel();bellyFenced = bellyID != nil;bellyID=nil
        preview.cancelFin();playFoundation=nil
        _=preview.teaseFrame(&nosePlay,at:now(),allowed:false)
    }
    private var canBeginFin: Bool {
        !isSleeping && !fullyPassThrough && !discardingInput && preview.isVisible && grab==nil &&
        !happiness.hasActiveContact && bellyID==nil && previewAt==nil && inflationAt==nil
    }
    private var approach=ForeheadApproach()
    private var rawBeganOnHead: Bool?
    private var rawRouteFailures:[PetWindowOwnership.Rejection:Int]=[:]
    private var recoveryGeneration=0
    private var recoveryResult=""
    private var rawHeadAccepted = 0, rawBellyAccepted = 0
    private var recentInput = RawTouchDigest()
    private var rawPauseFrames=0
    private var rawFingerFrames = 0, rawOutsideFrames = 0, rawOccludedFrames = 0
    private var rawPressedFrames = 0, rawLiftFenceFrames = 0, rawHeadHitFrames = 0
    private var rawEndingFrames = 0, rawCancelFrames = 0
    private var rawGateSummary: String {
        "触点 \(rawFingerFrames) · 额头 \(rawHeadHitFrames) · 窗口外 \(rawOutsideFrames) · 窗口遮挡/穿透 \(rawOccludedFrames) · 按下 \(rawPressedFrames) · 等待抬指 \(rawLiftFenceFrames) · 抬指 \(rawEndingFrames) · 中断 \(rawCancelFrames)"
    }
    private var rawContactPresent = false
    private var rawMustLift = false
    private var grab: HeadGrab?
    private var grabPose: PetPose?
    private var sawPhysicalGrabButton = false
    private var headFoundation: PetPose?
    private var shownPose = PetPose.rest
    private var trackpad: TrackpadFeedback
    private var retention=ForeheadRetention()
    private var leftHead = 0
    private var moodShowingDeadline=false
    private var lastProgressUI = -Double.infinity
    private var waitingForPrior=false
    private var launchPlacementFrames = 0
    private var pendingRawStart: Task<Void, Never>?
    private var previousTrialOpen: Bool {
        rawInput != nil && competingRawTrial()
    }
    private static func anotherRawTrialIsRunning() -> Bool {
        let rawVariants = [
            "local.puffpuff.trial.cove.bay", "local.puffpuff.trial.cove.crest", "local.puffpuff.trial.cove.reef", "local.puffpuff.trial.cove.reach", "local.puffpuff.trial.cove.drift", "local.puffpuff.trial.cove.current", "local.puffpuff.trial.cove.harbor", "local.puffpuff.trial.cove.touchdiagnostics",
            "local.puffpuff.probe",
            "local.puffpuff.trial.headrhythm", "local.puffpuff.trial.gentlerhythm",
            "local.puffpuff.trial.repeatpetting", "local.puffpuff.trial.pettingcrescendo",
            "local.puffpuff.trial.pettingexpressive", "local.puffpuff.trial.pettinginflate",
            "local.puffpuff.trial.pettinghappy", "local.puffpuff.trial.pettingexhale", "local.puffpuff.trial.motionpolish", "local.puffpuff.trial.edgeplay", "local.puffpuff.trial.nextexperience", "local.puffpuff.trial.nextrefined", "local.puffpuff.trial.moodcues", "local.puffpuff.trial.rubfeedback", "local.puffpuff.trial.rubinputcheck", "local.puffpuff.trial.rubrouting", "local.puffpuff.trial.rubrecovery", "local.puffpuff.trial.rubminimal", "local.puffpuff.trial.rubbubblefade", "local.puffpuff.trial.rubmoon", "local.puffpuff.trial.playinteractions", "local.puffpuff.trial.playpolish", "local.puffpuff.trial.expressionpolish", "local.puffpuff.trial.touchanywhere", "local.puffpuff.trial.pressmotion", "local.puffpuff.trial.foreheadaccess", "local.puffpuff.trial.bellyplay", "local.puffpuff.trial.bellyshow", "local.puffpuff.trial.cheekcomfort", "local.puffpuff.trial.cheekripples", "local.puffpuff.trial.lagoon", "local.puffpuff.trial.bloom", "local.puffpuff.trial.glide", "local.puffpuff.trial.pearl", "local.puffpuff.trial.cove", "local.puffpuff.trial.cove.background",
        ]
        return Set(rawVariants + [Bundle.main.bundleIdentifier].compactMap { $0 }).contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        }
    }
    private var eggVariant:HeadEggVariant = .exhale
    private var previewVariant:HeadEggVariant = .exhale
    private var shownEyeLook=SIMD2<Float>.zero
    private let rubBubble=PetRubBubble(),bubbleButton=NSSwitch()
    private var bellyWaves=BellyWaveTrail()
    private var releasedHeart=ReleasedHeart()
    private var cooldownMoon=CooldownMoon()
    private var bubblesEnabled=true
    private var attentionLevel=0.0, attentionFrame = -Double.infinity
    private let flipButton=NSButton()
    private let passThroughButton=NSSwitch()
    private var fullyPassThrough=false
    private var previewAt:Double?
    private var inflationAt: Double?
    // Process totals like trackpad.seenEggs. Count only an actual application of the
    // reward pose, not its selection, release, preview, or a cancelled pending show.
    private var lastHeadShowStart: Double?
    private var headShowsStarted = 0
    private var shownBreath = ExhaleBodyFrame.neutral
    private var shownModelScale = 1.0
    private var shownMouth = MouthPose.rest
    private let previewButton=NSButton()
    private let rhythmButton=NSSwitch()
    private let moodLabel=NSTextField(labelWithString:"")
    private let rhythmLabel=NSTextField(wrappingLabelWithString:"")
    private var matchedRhythm=true
    private var foreheadContacts = 0
    private var rawContactStarts = 0
    private var rawAwaitingStroke = false
    private var recognizedStrokes = 0
    private static let waitingHint="等待额头轻抚。普通触控板操作不会计入。"; private var rawTouchHint = PuffPuffApplication.waitingHint
    private let rawTouchLabel = NSTextField(labelWithString: "")
    private let primaryDown: () -> Bool
    private var motion: DesktopMotion?
    private var idleSigh = IdleSigh()
    private var statistics = TouchStatistics()
    private var previousSummary: String?
    private var mode: Mode?
    private var status = "Off"
    private var timer: Timer?
    private var statusItem: NSStatusItem?
    private var settings:PetSettingsWindow?
    private let statusLabel = NSTextField(labelWithString: "")
    private let rawButton = NSButton()
    private let background = NSSwitch()
    private let lossButton = NSButton()
    private let hapticsButton = NSSwitch()
    private let visibilityButton = NSButton()
    private let testFeedbackButton = NSButton()
    private let feedbackLabel = NSTextField(labelWithString: "")
    private var simulateLossOnNextContact = false
    private var discardingInput = false
    private var dragContactLocation: CGPoint?
    private var needsTouchUpdates = false
    private var isSleeping = false
    private var didObserveFrames = false

    init(
        rawInput: (any RawTouchInput)?,
        displayPreferences: UserDefaults = PetDisplayScale.preferences,
        competingRawTrial: @escaping @MainActor () -> Bool = PuffPuffApplication.anotherRawTrialIsRunning,
        primaryDown: @escaping () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 },
        feedback: @escaping @MainActor (NSHapticFeedbackManager.FeedbackPattern) -> Void = TrackpadFeedback.perform,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.competingRawTrial = competingRawTrial
        self.backgroundIntent = BackgroundPettingIntent(in:displayPreferences)
        self.primaryDown = primaryDown
        trackpad = TrackpadFeedback(enabled: displayPreferences.bool(forKey: TrackpadFeedback.preferenceKey), crescendo: true, performer: feedback)
        self.rawInput = rawInput
        self.now = now
        self.displayPreferences = displayPreferences
        bubblesEnabled=PetRubBubble.enabled(in:displayPreferences)
        matchedRhythm=PetSettingsWindow.savedRhythm(in:displayPreferences)
        preview = PettingWindow(scale: PetDisplayScale.saved(in: displayPreferences), now: now)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        waitingForPrior=previousTrialOpen
        setUpMenu()
        setUpControls()
        preview.modelStatusChanged = { [weak self] in
            self?.updateControls()
            self?.beginMotionIfReady()
            self?.restorePreferredRawIfReady()
        }
        preview.onEyeStart = { [weak self] in
            guard let self else{return}
            self.invalidatePlay(preservingEye:true)
            if self.mode == .raw && self.rawContactPresent {
                self.rawMustLift=true;self.interruptRawGesture(at:self.now())
            }
        }
        preview.onEyeClick = { [weak self] in
            guard let self else{return};self.needsTouchUpdates=true;self.scheduleFrames()
        }
        preview.finAllowed = { [weak self] in self?.canBeginFin==true }
        preview.onFinStart = { [weak self] in
            guard let self else{return}
            self.bellyTickle.interrupt();self.bellyPlay.cancel()
            _=self.preview.updateEyeFollow(at:self.now(),allowed:false)
            self.playFoundation=self.motion?.appearance.pose
            _=self.motion?.interrupt();self.needsTouchUpdates=true;self.scheduleFrames()
        }
        preview.setHeadHandler { [weak self] event, point in self?.grabEvent(event, point) }
        if !waitingForPrior {showAtLaunch()}
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(deviceWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(deviceDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        // Also covers an already-loaded visible model. The start opportunity is consumed once.
        restorePreferredRawIfReady()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        invalidatePlay();preview.cancelPointerSequence()
        clearRubVisual()
        _=preview.updateEyeFollow(at:now(),allowed:false)
        endGrab()
        trackpad.cancelEgg("显示器变化");showRhythm()
        happiness.cancel(at:now())
        guard let limits = preview.travelLimits else {
            backgroundIntent.armForVisibleCycle()
            finishSession(reason: "screen unavailable")
            resetMotion()
            return
        }
        beginMotionIfReady()
        restorePreferredRawIfReady()
        motion?.updateLimits(limits, at: now())
        if let origin = motion?.appearance.origin {
            preview.move(to: origin)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        finishSession(reason: "quit")
        resetMotion()
        preview.hide()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func applicationDidHide(_ notification: Notification) {
        backgroundIntent.armForVisibleCycle()
        finishSession(reason: "app hidden")
        resetMotion()
    }

    func applicationDidUnhide(_ notification: Notification) {
        beginMotionIfReady()
        restorePreferredRawIfReady()
    }

    private func setUpMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button { PufferMenuMark.configure(button) }
        let menu = NSMenu(title: "PuffPuff")
        let appMenu=NSMenu(title:"PuffPuff")
        appMenu.addItem(withTitle:"设置…",action:#selector(showControls),keyEquivalent:",").target=self
        appMenu.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"退出 PuffPuff",action:#selector(quit),keyEquivalent:"q").target=self
        let main=NSMenu();let itemMenu=NSMenuItem();itemMenu.submenu=appMenu;main.addItem(itemMenu);NSApp.mainMenu=main
        menu.addItem(withTitle:"设置…",action:#selector(showControls),keyEquivalent:",").target=self
        let size = NSMenuItem(title: "宠物尺寸", action: nil, keyEquivalent: "")
        size.submenu = sizeMenu
        for scale in PetDisplayScale.allCases {
            let choice = sizeMenu.addItem(withTitle: scale.title, action: #selector(chooseSize(_:)), keyEquivalent: "")
            choice.target = self
            choice.tag = scale.rawValue
            choice.state = scale == preview.displayScale ? .on : .off
        }
        menu.addItem(size)
        if rawInput != nil {
            menu.addItem(withTitle:"查看抚摸诊断…",action:#selector(showInputDigest),keyEquivalent:"").target=self
        }
        if rawInput != nil {menu.addItem(withTitle:"找个能摸头和肚皮的位置",action:#selector(requestRecovery),keyEquivalent:"").target=self}
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 PuffPuff", action: #selector(quit), keyEquivalent: "").target = self
        item.menu = menu
        statusItem = item
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let scale=PetDisplayScale(rawValue:sender.tag) else{return}
        applySize(scale)
    }

    private func applySize(_ scale: PetDisplayScale) {
        guard preview.displayScale != scale else{return}
        invalidatePlay()
        clearRubVisual()
        // Finish transient visual/click ownership, retaining the user's explicit input session.
        inflationAt=nil;previewAt=nil;headFoundation=nil
        _=preview.updateEyeFollow(at:now(),allowed:false)
        happiness.cancel(at:now());retention.close()
        if rawContactPresent {rawMustLift=true;interruptRawGesture(at:now())}
        endGrab()
        trackpad.cancelEgg("改变尺寸");showRhythm()
        let previousOrigin = preview.origin
        preview.resize(to: scale)
        if let point = dragContactLocation {
            // The physical pointer did not move; translate its last event into the reframed panel.
            dragContactLocation = CGPoint(x: previousOrigin.x + point.x - preview.origin.x,
                                          y: previousOrigin.y + point.y - preview.origin.y)
        }
        if let limits = preview.travelLimits {
            motion?.updateLimits(limits, at: now(), resizedOrigin: preview.origin)
        }
        scale.save(in: displayPreferences)
        for item in sizeMenu.items { item.state = item.tag == scale.rawValue ? .on : .off }
        updateControls()
    }

    private let diagnosticsReportButton = NSButton()

    private func setUpControls() {
        configure(rawButton, "重试", #selector(startRaw))
        rawButton.setAccessibilityLabel("重试后台抚摸")
        rawButton.setAccessibilityIdentifier("PuffPuff.Settings.retry")
        configure(rhythmButton, "彩蛋触感跟随动作", #selector(toggleRhythm))
        configure(bubbleButton,"在河豚旁显示心情气泡",#selector(toggleBubbles))
        bubbleButton.state=bubblesEnabled ? .on:.off
        bubbleButton.toolTip="轻抚时显示回应、进度和休息提示；关闭不会影响动画、触感或计分。"
        configure(previewButton,"预览满足呼气（仅动画）",#selector(previewEgg))
        previewButton.toolTip="停止抚摸时可预览；不发触感，不计入真实彩蛋或心情。"
        rhythmButton.state = matchedRhythm ? .on:.off
        rhythmButton.toolTip="关闭只看彩蛋动画；普通抚摸沿用触控板反馈设置。"
        moodLabel.font = .systemFont(ofSize:13,weight:.medium);moodLabel.setAccessibilityLabel("河豚心情")
        rhythmLabel.font = .systemFont(ofSize:11);rhythmLabel.preferredMaxLayoutWidth=328
        configure(background, "后台抚摸", #selector(toggleBackground))
        background.toolTip="关闭后会记住选择。隐藏河豚或系统睡眠时暂停监听。"
        configure(lossButton, "模拟下次触点中断", #selector(armInputLoss))
        configure(hapticsButton, "触控板反馈", #selector(toggleHaptics))
        hapticsButton.toolTip = "仅在 PuffPuff 中生效，不修改系统触控板设置。"
        configure(testFeedbackButton, "测试触控板反馈", #selector(testFeedback))
        // A tap-to-click may arrive after lift. For a physical click, ask while the finger is still down.
        _ = testFeedbackButton.sendAction(on: [.leftMouseDown])
        testFeedbackButton.toolTip = "With a Force Touch trackpad, physically press this button and keep one finger resting on it."
        rawTouchLabel.font = .systemFont(ofSize: 11)
        rawTouchLabel.textColor = .secondaryLabelColor
        feedbackLabel.font = .systemFont(ofSize: 11)
        feedbackLabel.textColor = .secondaryLabelColor
        configure(visibilityButton, "隐藏河豚", #selector(togglePufferfish))
        configure(diagnosticsReportButton, "查看会话报告…", #selector(showDiagnostics))

        configure(flipButton,"预览后空翻（仅动画）",#selector(previewFlip))
        configure(passThroughButton,"暂时让整只宠物穿透点击",#selector(togglePassThrough))
        passThroughButton.toolTip="让下方应用直接接收点击，并暂停宠物抚摸。回到这里可恢复。"
        updateControls()
    }

    // Construct the settings and its pages only when requested, never on pet launch.
    private func makeSettings() -> PetSettingsWindow {
        PetSettingsWindow(raw:rawInput != nil,status:statusLabel,visible:visibilityButton,background:background,
            retry:rawButton,feedback:hapticsButton,rhythm:rhythmButton,bubble:bubbleButton,passThrough:passThroughButton,mood:moodLabel,
            diagnosticItems:[rhythmLabel,rawTouchLabel,previewButton,flipButton,testFeedbackButton,feedbackLabel,diagnosticsReportButton,lossButton],
            sizeAction:{[weak self] scale in self?.applySize(scale)})
    }

    private func configure(_ control: NSSwitch, _ title: String, _ action: Selector) {
        control.setAccessibilityLabel(title)
        control.setAccessibilityIdentifier("PuffPuff.Settings." + NSStringFromSelector(action))
        control.target = self
        control.action = action
    }

    @objc private func toggleBackground() {
        if background.state == .on { startRaw() } else { stopPetting() }
    }

    private func configure(_ button: NSButton, _ title: String, _ action: Selector) {
        button.title = title
        button.target = self
        button.action = action
        button.bezelStyle = .rounded
    }

    private func updateControls() {
        switch preview.modelStatus {
        case .loading:
            statusLabel.stringValue = "正在载入河豚…"
        case .unavailable:
            statusLabel.stringValue = "无法载入河豚模型"
        case .pettingUnavailable:
            statusLabel.stringValue = "腹部交互尚不可用"
        case .ready:
            statusLabel.stringValue = "已显示 · " + (mode == .raw ? "后台抚摸中" : "双击后按住可拖动")
        case .hidden:
            statusLabel.stringValue = "已隐藏"
        }
        let canStart = mode == nil && preview.modelStatus == .ready && !isSleeping
        previewButton.isEnabled=canStart && previewAt==nil
        flipButton.isEnabled=previewButton.isEnabled
        passThroughButton.state = fullyPassThrough ? .on:.off
        rhythmButton.state = matchedRhythm ? .on:.off
        settings?.reflect(size:preview.displayScale)
        rawTouchLabel.isHidden = mode != .raw
        rawTouchLabel.stringValue = rawTouchHint
        // The switch is the saved choice, not a claim about physical device access.
        // A separate retry remains available after loss even with the preference on.
        background.state = rawInput != nil && backgroundIntent.enabled ? .on : .off
        background.isEnabled = rawInput != nil
        let retry = rawInput != nil && canStart && backgroundIntent.enabled &&
            (status == "Input Unavailable" || status == "Prior Raw" || fullyPassThrough)
        rawButton.isHidden = !retry
        rawButton.isEnabled = retry
        rawButton.title = fullyPassThrough ? "恢复互动" : "重试"
        if fullyPassThrough && preview.isVisible { statusLabel.stringValue = "已显示 · 点击穿透中" }
        if rawInput != nil && backgroundIntent.enabled && status == "Input Unavailable" && mode == nil && preview.isVisible {
            statusLabel.stringValue = "后台抚摸暂不可用，可在交互页重试。"
        }
        let lossArmed = simulateLossOnNextContact || discardingInput
        lossButton.isEnabled = mode != nil && !lossArmed
        lossButton.title = lossArmed ? "已准备模拟中断" : "模拟下次触点中断"
        hapticsButton.state = trackpad.enabled ? .on : .off
        testFeedbackButton.isEnabled = trackpad.enabled && !isSleeping
        refreshFeedbackLabel();showRhythm()
        visibilityButton.title = waitingForPrior ? "旧版退出后，显示新版" : (preview.isVisible ? "隐藏河豚" : "显示河豚")
        if status == "Prior Raw" && backgroundIntent.enabled {statusLabel.stringValue="请先退出此前的 PuffPuff 触感试用版，再开启后台抚摸。"}
        if waitingForPrior {statusLabel.stringValue="旧版未退出。新版暂不显示鱼、不监听。"}
    }

    @objc private func toggleBubbles(){
        bubblesEnabled=bubbleButton.state == .on
        displayPreferences.set(bubblesEnabled,forKey:PetRubBubble.key)
        if !bubblesEnabled {clearRubVisual()}
    }
    @objc private func togglePassThrough(){
        fullyPassThrough=passThroughButton.state == .on
        if fullyPassThrough {invalidatePlay();endGrab();rawMustLift=rawContactPresent;interruptRawGesture(at:now())}
        preview.setFullyPassThrough(fullyPassThrough)
        if !fullyPassThrough {restorePreferredRawIfReady()}
        updateControls()
    }
    @objc private func previewFlip(){beginPreview(.backflip)}
    @objc private func previewEgg(){beginPreview(.exhale)}
    private func beginPreview(_ variant:HeadEggVariant){
        guard mode == nil, preview.isVisible, !isSleeping, previewAt==nil else{return}
        invalidatePlay();preview.cancelPointerSequence()
        previewVariant=variant;previewAt=now();previewButton.isEnabled=false;flipButton.isEnabled=false
        needsTouchUpdates=true;scheduleFrames();showRhythm()
    }
    private func showRhythm(){
        let ms=trackpad.eggRequests.map(String.init).joined(separator:" / ")
        let progress=String(format:"%.1f",happiness.qualifyingSeconds)
        func label(_ phase:HeadPettingStage)->String {
            switch phase {case .calm:"平淡";case .curious:"开始喜欢";case .pleased:"很舒服";case .delighted:"非常喜欢"}
        }
        let remaining=happiness.celebrationCooldownRemaining(at:now())
        moodShowingDeadline=remaining>0
        let rest=HeadMoodCues.restPhase(remaining:remaining,variant:eggVariant)
        let waiting=remaining>0 ? " · 下次彩蛋最早 \(Int(ceil(remaining))) 秒后" : ""
        let next=happiness.nextMilestone.map{String(format:" → %@：%.1f 秒",label($0.stage),$0.seconds)} ?? ""
        let mood:String
        if previewAt != nil {mood="仅预览动画，不改变心情"}
        else if happiness.presentation.pending {mood="爱心已满，抬指看彩蛋"}
        else if let start = inflationAt {mood = lastHeadShowStart == start ? "彩蛋播放中" : "彩蛋准备中"}
        else if remaining>0 {
            switch rest {case .none:mood="开心极了！";case .sleepy:mood="满足了，眼皮有点沉";case .resting:mood="正眯着眼歇一会儿";case .waking:mood="伸伸鳍，精神慢慢回来了"}
        } else if mode == nil {mood="自在游动"}
        else if !happiness.isEggRearmed {mood="还在回味，歇一会儿再摸"}
        else if !happiness.hasActiveContact && happiness.stage == .calm {mood="精神不错，可以摸摸额头"}
        else {mood=label(happiness.stage)}
        let summary: String
        if waitingForPrior { summary = "请先退出旧版，再显示河豚。" }
        else if fullyPassThrough { summary = "点击穿透中，抚摸已暂停。" }
        else if backgroundIntent.enabled && mode == nil && (status == "Input Unavailable" || status == "Prior Raw") {
            summary = status == "Prior Raw" ? "请先退出旧版，再重试。" : "暂时无法连接触控板，请重试。"
        }
        else if rawInput != nil && !backgroundIntent.enabled { summary = "关闭后仍能用鼠标点击河豚。" }
        else if mode == nil && backgroundIntent.enabled && rawInput != nil { summary = "河豚显示且就绪后开始监听。" }
        else { summary = "心情："+mood+waiting }
        if summary != moodLabel.stringValue {moodLabel.stringValue=summary}
        var detail=""
        if mode == .raw && remaining<=0 && !happiness.presentation.pending {
            let s=happiness.rubFeedback(at:now())
            if let cue=RubBubbleCue.cue(s,stage:happiness.stage,remaining:0,variant:eggVariant,celebrating:false,armed:happiness.isEggRearmed){
                detail=" · "+cue.title+"："+cue.detail
            }
        }
        let caption=previewAt == nil ? "触感："+trackpad.eggResult+detail : "仅预览动画，不计数、不发触感"
        let diagnostic="心情："+mood+waiting+" · 有效 "+progress+" 秒"+(remaining>0 || happiness.presentation.pending ? "" : next)+"\n前额 \(foreheadContacts) · 离区 \(leftHead) · 边缘接续 \(retention.softEntries)\n摸头彩蛋：达标 \(trackpad.seenEggs) · 已开播 \(headShowsStarted)\n"+caption+(ms.isEmpty ? "" : " ("+ms+" ms)")
        // Raw frames are aggregate input diagnostics, not evidence of petting; report
        // them once on Stop instead of continuously presenting normal desktop use as touch.
        let report = diagnostic
        if report != rhythmLabel.stringValue {rhythmLabel.stringValue=report}
    }
    @objc private func toggleRhythm(){
        matchedRhythm=rhythmButton.state == .on
        displayPreferences.set(matchedRhythm,forKey:PetSettingsWindow.rhythmKey)
        if !matchedRhythm{trackpad.cancelEgg("改为仅动画")}
        showRhythm()
    }
    @objc private func showControls() {
        if settings == nil { settings = makeSettings() }
        updateControls()
        settings?.present()
    }

    private func showAtLaunch() {
        launchPlacementFrames = rawInput != nil && backgroundIntent.enabled ? 3 : 0
        preview.show()
        // The main actor can resume before the first display tick. Do not
        // wait for an input event or a Settings action to verify the launch.
        if launchPlacementFrames > 0 {
            Task { @MainActor [weak self] in
                guard let self, self.launchPlacementFrames > 0, self.motion != nil else { return }
                self.finishLaunchPlacement()
            }
        }
    }

    private func finishLaunchPlacement() {
        // The model can be ready *before* the renderer is in WindowServer's
        // list. Use only the first few display frames, never a recurring probe.
        // Keep the listener live; any real interaction wins over placement.
        guard settings == nil, backgroundIntent.enabled, !isSleeping, !fullyPassThrough,
              grab == nil, !preview.nativeOwner, !primaryDown(), !rawContactPresent,
              !happiness.hasActiveContact, !session.hasActiveContact,
              let limits = preview.travelLimits else { launchPlacementFrames = 0; return }
        switch preview.launchPlacement() {
        case .pending: launchPlacementFrames -= 1
        case .keep: launchPlacementFrames = 0
        case .place(let origin):
            launchPlacementFrames = 0
            motion?.updateLimits(limits, at:now(), resizedOrigin:origin)
            preview.move(to:origin)
            // Geometry never grants input. Each real touch still checks the
            // presented mesh, current WindowServer frame and opaque occlusion.
        }
    }

    private func cancelPendingRawStart() {
        pendingRawStart?.cancel()
        pendingRawStart = nil
    }
    private func deferRawStart(by delay: Duration) {
        guard pendingRawStart == nil else { return }
        pendingRawStart = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.pendingRawStart = nil
            self.restorePreferredRawIfReady()
        }
    }

    private func restorePreferredRawIfReady() {
        guard rawInput != nil, mode == nil, pendingRawStart == nil,
              !isSleeping, !NSApp.isHidden else { return }
        if waitingForPrior {
            // A launch during another Raw trial's shutdown must not get stranded
            // with neither a fish nor a listener. Only poll while that trial exists.
            guard !previousTrialOpen else { deferRawStart(by:.milliseconds(750)); return }
            waitingForPrior = false
            // A saved Off still gets a visible local pet after the previous
            // trial exits, but never a raw consumer.
            showAtLaunch()
            return
        }
        guard backgroundIntent.enabled, !fullyPassThrough, preview.isVisible,
              preview.modelStatus == .ready else { return }
        if previousTrialOpen {
            status = "Prior Raw"; updateControls()
            deferRawStart(by:.milliseconds(750))
            return
        }
        guard backgroundIntent.takeStartIfReady(true) else { return }
        connectRaw()
    }
    @objc private func startRaw() {
        guard rawInput != nil,mode == nil else {return}
        cancelPendingRawStart()
        backgroundIntent.choose(true,in:displayPreferences)
        // Only the explicit start button ends a temporary pass-through pause.
        if fullyPassThrough {fullyPassThrough=false;preview.setFullyPassThrough(false)}
        restorePreferredRawIfReady()
        updateControls()
    }
    private func connectRaw() {
        guard let rawInput, mode == nil else {return}
        endGrab()
        session.stop(); dragContactLocation=nil
        let generation = beginSession(.raw)
        let started = rawInput.start { [weak self] snapshot in
            guard let self else { return }
            self.receiveRaw(snapshot, generation:generation, pointer:self.preview.pointerEvidence)
        } ended: { [weak self] in
            guard let self, self.session.generation == generation else { return }
            self.finishSession(reason: "stream ended", unavailable: true)
        }
        if started {
            // Never dismiss Settings, move the pet or activate a window just to connect the input.
            // The menu still offers a deliberate, separately verified move if the forehead is covered.
            log.notice("Started Background Trackpad with one consumer")
        } else {
            finishSession(reason: "listener could not start", unavailable: true, preserveLaunchPlacement: true)
            if let delay = backgroundIntent.retryFailedRegistration() { deferRawStart(by:delay) }
        }
    }

    @objc private func requestRecovery() {
        guard mode == .raw else {showControls();settings?.display(.interaction);return}
        planRecovery(explicit:true)
    }
    private func planRecovery(explicit:Bool) {
        recoveryGeneration += 1
        let wanted=recoveryGeneration
        recoveryResult=""
        Task { @MainActor [weak self] in
            // Let the explicit menu click/lift settle without dismissing Settings.
            try? await Task.sleep(for:.milliseconds(180))
            guard let self else{return}
            @MainActor func active()->Bool {
                recoveryGeneration==wanted && mode == .raw && preview.isVisible && !isSleeping && !fullyPassThrough
            }
            @MainActor func handsOff()->Bool {
                grab==nil && !primaryDown() && !rawContactPresent && !happiness.hasActiveContact && !session.hasActiveContact
                    && previewAt==nil && inflationAt==nil
            }
            for _ in 0..<5 where active() && !handsOff() {try? await Task.sleep(for:.milliseconds(100))}
            guard active() else{return}
            guard handsOff() else{if explicit {reportRecovery("请在手指离开触控板后再选一次。",show:true)};return}
            var state=preview.checkDisplayedTargets()
            if case .uncertain=state {
                try? await Task.sleep(for:.milliseconds(130))
                guard active(),handsOff() else{return}
                state=preview.checkDisplayedTargets()
            }
            switch state {
            case .usable:reportRecovery("当前位置可以摸头和肚皮。",show:false);return
            case .uncertain:reportRecovery("暂时无法确认额头和肚皮的位置；没有移动。",show:explicit);return
            case .covered(let targets):
                guard let dest=preview.recoveryDestination(targets),let limits=preview.travelLimits else{
                    reportRecovery("没有找到头和肚皮都无遮挡的位置；请先移开上方窗口。",show:explicit);return
                }
                clearRubVisual()
                let old=preview.origin
                motion?.updateLimits(limits,at:now(),resizedOrigin:dest);preview.move(to:dest)
                try? await Task.sleep(for:.milliseconds(110))
                guard active() else{return}
                if case .usable=preview.checkDisplayedTargets() {
                    reportRecovery("已移至附近能摸头和肚皮的位置。",show:false);return
                }
                if handsOff() {
                    motion?.updateLimits(limits,at:now(),resizedOrigin:old);preview.move(to:old)
                }
                reportRecovery("新位置仍有遮挡，无法同时摸到头和肚皮。",show:explicit)
            }
        }
    }
    private func reportRecovery(_ result:String,show:Bool) {
        recoveryResult=result
        log.notice("Explicit session location check: \(result, privacy:.public)")
        if show {showControls();settings?.display(.general);statusLabel.stringValue=result}
        else if !result.isEmpty {statusLabel.stringValue=result}
    }
    private func receiveRaw(_ sample: TouchSnapshot, generation: UInt64, pointer:PettingWindow.PointerEvidence) {
        guard mode == .raw, session.generation == generation, !discardingInput else { return }
        let down = primaryDown()
        if sample.contact != nil { launchPlacementFrames = 0 }
        let wasInContact=rawContactPresent
        if (sample.contact != nil && (releasedHeart.isFading || bellyWaves.isFading)) || sample.end == .cancelled {clearRubVisual()}
        rawContactPresent = sample.contact != nil
        let hit=pointer.hit.rubSurface,point=pointer.local
        let routed=rawContactPresent && pointer.available
        // The same physical finger can move the pointer from another application's
        // workspace onto a visible forehead before starting its first rub. Nothing
        // outside can earn feedback, score, a visual or ownership.
        if sample.contact == nil {
            bellyBeats.reset()
            approach.reset()
            if sample.end == .cancelled, wasInContact { rawMustLift=true }
        }
        if rawContactPresent {
            rawFingerFrames += 1
            if hit.pettingHead != nil { rawHeadHitFrames += 1 }
            if !pointer.within { rawOutsideFrames += 1 }
            else if !routed {
                rawOccludedFrames += 1
                if pointer.paused {rawPauseFrames += 1}
                else if case .blocked(let reason)=pointer.route {rawRouteFailures[reason,default:0]+=1}
            }
            if down || grab != nil { rawPressedFrames += 1 }
            if rawMustLift { rawLiftFenceFrames += 1 }
        } else if sample.end == .released { rawEndingFrames += 1 }
        else { rawCancelFrames += 1 }
        if let c=sample.contact, !routed, !down, !rawMustLift, freeApproachOutside(pointer) {
            rawBeganOnHead=false;bellyFenced=true
            _=approach.step(c,screen:preview.playPointer,at:sample.uptime,head:false)
            return
        }
        if grab != nil || down || rawMustLift || (rawContactPresent && !routed) {
            bellyTickle.interrupt();bellyEdge.reset();bellyBeats.reset()
            if rawContactPresent && !rawMustLift && happiness.hasActiveContact {
                // Only a previously accepted head touch may earn interruption guidance.
                noteRawTouch("这次轻抚已中断。重新触到可见额头即可。")
            } else if sample.end == .released { noteRawTouch(Self.waitingHint) }
            clearRubVisual()
            if rawContactPresent {
                bellyPlay.cancel();bellyID=nil;bellyFenced=true
                if !rawMustLift && (rawBeganOnHead == true || session.hasActiveContact || happiness.hasActiveContact || trackpad.egg != nil) {
                    interruptRawGesture(at: sample.uptime)
                }
                approach.forbid();rawMustLift = true
            } else {
                // Ambiguous cancellation is not a physical lift; wait for the source's true release.
                if sample.end == .released { rawMustLift = false;rawAwaitingStroke=false;bellyFenced=false;bellyID=nil;bellyPlay.cancel() }
                rawBeganOnHead = nil
                _ = happiness.consume(sample, headHit:nil, allowsFeedback:false)
                _ = session.receive(TouchSnapshot(uptime:sample.uptime,end:sample.end ?? .cancelled),
                                    in:generation,isWithinPettingRegion:false)
            }
            return
        }
        var fresh = rawBeganOnHead == nil && sample.contact != nil
        if let c=sample.contact, rawBeganOnHead != true {
            if preview.nativeOwner || bellyID != nil || session.hasActiveContact ||
               pointer.rawBellyX != nil || hit.eye != nil || hit.fin != nil || hit == .snout {
                approach.forbid()
            }
            if !fresh && approach.step(c,screen:preview.playPointer,at:sample.uptime,head:hit.pettingHead != nil) {
                // Ownership and motion integrators start with this sample, not the
                // original landing. Never reassign a finger already used for belly/head.
                fresh=true
            } else if fresh {
                approach.reset()
                if pointer.rawBellyX != nil || hit.eye != nil || hit.fin != nil || hit == .snout || preview.nativeOwner {approach.forbid()}
                _=approach.step(c,screen:preview.playPointer,at:sample.uptime,head:hit.pettingHead != nil)
            }
        }
        if fresh {
            // Only a genuine new target takes over an already released performance.
            // A plain hover or an unconfirmed slide-in has no motion privilege.
            if !preview.nativeOwner, hit.pettingHead != nil || pointer.rawBellyX != nil {
                if inflationAt != nil {
                    inflationAt = nil
                    happiness.discardPresentation()
                    cooldownMoon.abort()
                }
                if bellyTickle.presentation.beganAt != nil || hit.pettingHead != nil ||
                   (bellyTickle.hasHandoff && bellyTickle.cooling(at: sample.uptime)) {
                    bellyTickle.takeOver(shownPlay.tickle, at: sample.uptime)
                }
            }
            bellyFenced = pointer.rawBellyX==nil || preview.nativeOwner || inflationAt != nil || previewAt != nil
            if hit.pettingHead != nil {
                if preview.nativeOwner { bellyTickle.interrupt() }
                bellyPlay.cancel(); preview.cancelFin()
            }
            rawContactStarts += 1
            rawAwaitingStroke = hit.pettingHead != nil && !down
            rawBeganOnHead = hit.pettingHead != nil
            if hit.pettingHead != nil && !down {
                foreheadContacts += 1
                noteRawTouch("额头已接住。不要按下，轻轻来回摸。")
            }
        }
        let headOwns = rawBeganOnHead == true
        let hadHead=happiness.hasActiveContact
        if sample.end == .released, wasInContact, headOwns, hadHead,
           bubblesEnabled, !isSleeping, !fullyPassThrough, preview.isVisible, previewAt==nil, inflationAt==nil,
           happiness.celebrationCooldownRemaining(at:sample.uptime)<=0 {
            // Capture the on-screen heart BEFORE the semantic release clears the gesture.
            // Never manufacture a celebration, haptic, score, or heart from raw input alone.
            releasedHeart.didLift(at:sample.uptime,arrival:now(),visible:rubBubble.visibleCue)
        }
        // A terminal carries no new hit. Recheck the existing owner against the
        // real published surface before retention.sample closes the physical lease.
        let verifiedHeadLift = sample.end == .released && wasInContact && hadHead && headOwns
            && pointer.available && !pointer.paused && !preview.nativeOwner && !retention.isSuspended
            && (-0.002...0.15).contains(now() - sample.uptime)
            && retention.resolve(hit, point: point, at: sample.uptime, scale: preview.displayScale) != nil
        let headHit=retention.sample(sample.contact,hit,point:point,at:sample.uptime,scale:preview.displayScale,new:fresh,eligible:headOwns && !down,provenRub:happiness.progressState == .qualifiedBout)
        let edgePause=retention.isSuspended || retention.resumed
        if hadHead && sample.contact != nil && headHit==nil && !down && !edgePause {leftHead+=1;showRhythm()}
        if retention.isSuspended {
            noteRawTouch("眉缘暂缓计分，轻轻移回额头即可继续。")
        } else if happiness.hasActiveContact && sample.contact != nil && headHit == nil {
            rawAwaitingStroke = false
            noteRawTouch("Left the forehead or pressed. Lift to retry.")
        }
        let arrival = now()
        let allowed = grab == nil && trackpad.headEligible(at: arrival, sampleTime: sample.uptime)
        let oldEgg=happiness.celebrationGeneration,oldStage=happiness.stage
        let heldReward = happiness.presentation.pending
        let canRequest = (headOwns || sample.contact == nil) && happiness.consume(
            sample, headHit: headHit, allowsFeedback: allowed, pauseAtEdge: edgePause, verifiedLift: verifiedHeadLift)
        if heldReward && !happiness.presentation.pending {
            if verifiedHeadLift, let start = happiness.presentation.beganAt {
                inflationAt = start
                cooldownMoon.earned(anchor: point, began: start, duration: eggVariant.visualDuration)
            } else { cooldownMoon.abort() }
            showRhythm()
        }
        // Acknowledgement is visual, on acquisition, not a sample tick or a motor event.
        if sample.contact != nil && headHit != nil && !edgePause && happiness.hasActiveContact {
            releasedHeart.record(at:sample.uptime,point:point)
        }
        if fresh && happiness.hasActiveContact {
            rawHeadAccepted += 1
            if bubblesEnabled,headOwns,headHit != nil,!edgePause,previewAt==nil,inflationAt==nil {
                cooldownMoon.freshRevisit(anchor:point,at:arrival,remaining:happiness.celebrationCooldownRemaining(at:arrival))
            }
            updateRubBubble(at:arrival,pointer:pointer)
        }
        if !hadHead, happiness.hasActiveContact {
            motion?.beginPetting(at: arrival, sigh: &idleSigh)
        }
        let newEgg=happiness.celebrationGeneration != oldEgg
        if newEgg,let began=happiness.celebrationBeganAt,let variant=happiness.celebrationVariant {
            eggVariant=variant
            // Selection, cooldown and tactile lease start now. Only the large
            // visual waits for an ordinary lift of this same accepted contact.
            cooldownMoon.earned(anchor:point,began:began,duration:variant.visualDuration)
            releasedHeart.reset();rubBubble.hide()
            let key=sample.contact.map{EggBeatLease.Key(session:generation,egg:happiness.celebrationGeneration,finger:$0.identity)}
            trackpad.newEgg(key,began:began,now:arrival,matched:matchedRhythm)
        }
        if oldStage != happiness.stage || newEgg {showRhythm()}
        if happiness.lastFeedbackOpportunity == .onset {
            rawAwaitingStroke = false
            recognizedStrokes += 1
            if !canRequest {
                noteRawTouch(trackpad.enabled ? "Stroke recognized. Feedback held this time." : "Stroke recognized. Trackpad Feedback is off.")
            }
        }
        if canRequest, !newEgg, let event = happiness.lastFeedbackEvent {
            let source: TrackpadFeedback.Source
            switch event { case .onset: source = .stroke; case .continued: source = .continued; case .stage: source = .stage }
            if trackpad.request(source, at: arrival, active: NSApp.isActive, sampleTime: sample.uptime) {
                refreshFeedbackLabel()
                if source == .stroke {
                    noteRawTouch("Stroke start requested #" + String(trackpad.counts[.stroke] ?? 0))
                }
            }
        }
        if let lease=trackpad.egg {
            if let c=sample.contact,headHit != nil,!down,NSEvent.pressedMouseButtons==0,grab==nil,matchedRhythm,
               happiness.isCelebrating,happiness.hasFreshRubMotion(at:arrival),!isSleeping,
               lease.valid(.init(session:generation,egg:happiness.celebrationGeneration,finger:c.identity),at:arrival,motion:true),
               (-0.001...0.045).contains(arrival-sample.uptime){
                // Only a fresh same-finger input may ask for a beat. Update the authored pose on the
                // very same main-thread call, then submit; the ordinary display timer never emits it.
                if lease.due(at:arrival),happiness.hasDirectionalStep(inSampleAt:sample.uptime) {advanceFrame(at:arrival,beatSample:sample)}
            }else{trackpad.cancelEgg("抬指、离区或无新鲜揉动");showRhythm()}
        }
        if headOwns {
            // A physical contact that began on the head cannot also become a belly stroke.
            needsTouchUpdates = true
            scheduleFrames()
        } else if sample.contact == nil || bellyID != nil || session.hasActiveContact || (!bellyFenced && pointer.rawBellyX != nil) {
            // An unowned approach is not a belly contact; feeding the generic session
            // would create an owner/watchdog even with isWithinPettingRegion=false.
            let patch = preview.routedBellyPatch(pointer,continuing:bellyID != nil)
            var leavingEarnedPose=false
            if let c=sample.contact {
                let live=(-0.002...0.15).contains(now()-sample.uptime)
                let conflict=preview.nativeOwner || happiness.hasActiveContact || isSleeping || fullyPassThrough
                if !bellyFenced,bellyID==c.identity,live,!conflict,patch==nil,
                   bellyEdge.mayPause(c.identity,at:point,time:sample.uptime,scale:preview.displayScale,
                     near:BellyCheekPatch.nearEdge(pointer.hit,pointer.bellyPoint)) {
                    suspendBellyCues()
                    return // No tap, stage time, reversal or deformation credit off-patch.
                }
                let expiredEdge=bellyEdge.paused && (!bellyEdge.recent(sample.uptime) || bellyID != c.identity)
                if live && !conflict && routed && bellyID==c.identity && (expiredEdge || patch==nil) {
                    // The projected skin can leave a perfectly visible cursor before
                    // the next display tick. Match the display-side exit path.
                    bellyTickle.leaveVisiblePatch(at:sample.uptime)
                    leavingEarnedPose = bellyTickle.hasHandoff || bellyTickle.frame(at:sample.uptime) != .rest
                } else if !live || conflict || expiredEdge {bellyTickle.interrupt()}
                if !live || conflict || expiredEdge {
                    bellyFenced=true;bellyID=nil;bellyPlay.cancel();bellyEdge.reset();bellyBeats.reset()
                }
                if patch != nil && !bellyFenced {
                    if bellyEdge.paused {bellyTickle.rebase(c,at:sample.uptime);bellyPlay.rebase(c,at:sample.uptime);suspendBellyCues()}
                    bellyEdge.verified(c.identity,point:point,at:sample.uptime)
                } else {bellyEdge.reset()}
            } else {
                // A terminal cannot be the first sample to re-establish a paused patch.
                if bellyTickle.presentation.pending && (bellyEdge.paused || patch == nil) {
                    // A visible exit can coincide with lift, before the next input or display tick.
                    // Revoke the pending reward now, but keep the already-visible short landing.
                    if sample.end == .released, wasInContact, bellyID != nil, !bellyFenced,
                       pointer.available, !pointer.paused, !preview.nativeOwner, !fullyPassThrough,
                       !isSleeping, (-0.002...0.15).contains(now() - sample.uptime) {
                        bellyTickle.leaveVisiblePatch(at: sample.uptime)
                    } else { bellyTickle.interrupt() }
                }
                bellyEdge.reset()
            }
            _ = receive(sample, generation:generation, bellyHit:patch?.horizontal,bellyPoint:patch?.point)
            // Fenced samples no longer reach the generic recognizer. Retire its
            // watchdog here, or it will cut the earned pose off 0.75 s later.
            // This also forbids re-entry until a physical lift; no input is replayed.
            if leavingEarnedPose {session.quarantineCurrentContact(at:sample.uptime)}
            if let c=sample.contact {
                let visualOK=bubblesEnabled && !down && !rawMustLift && !preview.nativeOwner && grab==nil &&
                    previewAt==nil && inflationAt==nil && !fullyPassThrough && !isSleeping &&
                    (!bellyTickle.cooling(at:sample.uptime) || bellyTickle.presentation.pending)
                if visualOK,patch != nil,routed,bellyID==c.identity,!bellyFenced {
                    bellyWaves.record(id:c.identity,at:sample.uptime,arrival:now(),anchor:point,
                                      seconds:bellyTickle.seconds,turns:bellyTickle.turns)
                } else {bellyWaves.suspend()}
            } else if sample.end == .released {
                bellyWaves.lift(at:sample.uptime,arrival:now(),shown:rubBubble.visibleCue)
            } else {bellyWaves.suspend()}
        }
        if sample.contact == nil {
            if sample.end == .released {noteRawTouch(Self.waitingHint)}
            else if rawAwaitingStroke {noteRawTouch("这次轻抚已中断。重新触到可见额头即可。")}
            rawAwaitingStroke = false
            rawBeganOnHead = nil
            if sample.end == .released && (bellyWaves.isFading || releasedHeart.isFading || happiness.celebrationCooldownRemaining(at:now())>0) {
                updateRubBubble(at:now())
            } else {clearRubVisual()}
        }
    }

    private func suspendBellyCues() {
        bellyBeats.pause();bellyWaves.suspend()
        if rubBubble.visibleCue?.kind == .bellyWaves {rubBubble.hide()}
    }

    private func freeApproachOutside(_ pointer:PettingWindow.PointerEvidence)->Bool {
        guard case .blocked(.offWindow)=pointer.route else{return false}
        return !pointer.within && !pointer.paused && preview.isVisible && preview.modelStatus == .ready &&
            !isSleeping && !fullyPassThrough && grab==nil && !preview.nativeOwner && !rawMustLift &&
            rawBeganOnHead != true && bellyID==nil && !session.hasActiveContact && !happiness.hasActiveContact
    }

    private func noteRawTouch(_ message: String) {
        guard rawTouchHint != message else { return }
        rawTouchHint = message
        rawTouchLabel.stringValue = message
    }

    private func interruptRawGesture(at time: Double) {
        bellyTickle.interrupt();bellyEdge.reset();bellyBeats.reset()
        approach.forbid()
        bellyPlay.cancel();bellyFenced = rawContactPresent;bellyID=nil
        clearRubVisual()
        retention.close()
        happiness.cancel(at:time)
        rawAwaitingStroke = false
        rawBeganOnHead = nil
        headFoundation = nil
        inflationAt = nil
        trackpad.cancelEgg("原生拖动接管")
        session.quarantineCurrentContact(at: time)
    }

    private func clearRubVisual(){bellyWaves.suspend();releasedHeart.reset();cooldownMoon.abort();rubBubble.hide()}

    private func updateRubBubble(at t:Double,pointer:PettingWindow.PointerEvidence?=nil,liveBelly:Bool=false) {
        // Only this one panel can own the visual. A forehead award/active forehead
        // overrides the abdomen. A real belly gesture can coexist with head cooldown.
        if !happiness.hasActiveContact,rawBeganOnHead != true,bellyWaves.isFading || liveBelly,
           bubblesEnabled,mode == .raw,preview.isVisible,!fullyPassThrough,!isSleeping,!discardingInput,
           grab==nil,!rawMustLift,!primaryDown(),!preview.nativeOwner,previewAt==nil,inflationAt==nil,
           (!bellyTickle.cooling(at:t) || bellyTickle.presentation.pending),let w=bellyWaves.frame(at:t) {
            if w.fading {
                guard !rawContactPresent,preview.hasPresentedRoute(at:preview.bubbleAnchor.convertPoint(toScreen:w.anchor))
                    else {clearRubVisual();return}
            } else if !liveBelly || !rawContactPresent || bellyID==nil || bellyFenced {clearRubVisual();return}
            releasedHeart.reset();cooldownMoon.abort()
            rubBubble.update(.belly(w.lines),render:preview.bubbleAnchor,avoiding:settings?.bubbleExclusions ?? [],
                             opacity:w.opacity,isFading:w.fading)
            return
        }
        if releasedHeart.isFading {
            guard bubblesEnabled,mode == .raw,preview.isVisible,!isSleeping,!discardingInput,!fullyPassThrough,
                  grab==nil,!rawMustLift,!primaryDown(),previewAt==nil,!rawContactPresent,inflationAt==nil,
                  let fading=releasedHeart.frame(at:t) else{clearRubVisual();return}
            // Validate the last accepted point on the presented fish, not the cursor after lift.
            let anchor=preview.bubbleAnchor.convertPoint(toScreen:fading.anchor)
            guard preview.hasPresentedRoute(at:anchor) else{clearRubVisual();return}
            rubBubble.update(fading.cue,render:preview.bubbleAnchor,avoiding:settings?.bubbleExclusions ?? [],
                             opacity:fading.opacity,isFading:true)
            return
        }
        guard bubblesEnabled,mode == .raw,preview.isVisible,!isSleeping,!discardingInput,!fullyPassThrough,
              grab==nil,!rawMustLift,!primaryDown(),previewAt==nil else{clearRubVisual();return}
        let remaining=happiness.celebrationCooldownRemaining(at:t)
        let owned=rawContactPresent && rawBeganOnHead==true && happiness.hasActiveContact
        if owned, happiness.presentation.pending {
            let contact = preview.currentVisualEvidence(pointer)
            guard contact.available else { clearRubVisual(); return }
            // Stay on the earned heart until the finger releases. The moon belongs
            // to the visual finish; this receipt never changes the cooldown clock.
            let cue = RubBubbleCue.earnedHeart(happiness.rubFeedback(at: t).phase)
            rubBubble.update(cue, render: preview.bubbleAnchor, avoiding: settings?.bubbleExclusions ?? [])
            return
        }
        if remaining>0 {
            // An existing finger may continue an already-authorized display; only a *fresh*
            // accepted head contact can start a new reminder. Other desktop input stays quiet.
            if rawContactPresent && !owned {clearRubVisual();return}
            guard inflationAt==nil,let moon=cooldownMoon.frame(at:t,remaining:remaining) else{
                rubBubble.hide();return
            }
            let screen=preview.bubbleAnchor.convertPoint(toScreen:moon.anchor)
            guard preview.hasPresentedRoute(at:screen) else{clearRubVisual();return}
            rubBubble.update(.moon,render:preview.bubbleAnchor,avoiding:settings?.bubbleExclusions ?? [],opacity:moon.opacity)
            return
        }
        cooldownMoon.reset()
        guard rawContactPresent,rawBeganOnHead==true else{clearRubVisual();return}
        // Visual-only, same-call evidence sampled before applying the next pose. Input,
        // haptics and actual aperture placement retain their independent current checks.
        let contact = preview.currentVisualEvidence(pointer)
        guard contact.available else{clearRubVisual();return}
        let sample=happiness.rubFeedback(at:t)
        let ended=sample.phase == .needsFreshLift && contact.hit.pettingHead != nil
        guard owned || ended else{clearRubVisual();return}
        let cue=RubBubbleCue.cue(sample,stage:happiness.stage,remaining:remaining,variant:eggVariant,
                                  celebrating:inflationAt != nil,armed:happiness.isEggRearmed)
        rubBubble.update(cue,render:preview.bubbleAnchor,avoiding:settings?.bubbleExclusions ?? [])
        if owned {releasedHeart.didShow(rubBubble.visibleCue)}
    }

    private func grabEvent(_ event: NSEvent.EventType, _ point: CGPoint) {
        guard !fullyPassThrough, preview.isVisible, !isSleeping else { return }
        switch event {
        case .leftMouseDown:
            guard grab == nil, let current = motion?.appearance else { return }
            invalidatePlay()
            if mode == .raw {
                rawMustLift = rawMustLift || rawContactPresent
                interruptRawGesture(at:now())
            } else { happiness.cancel(at:now());session.stop();dragContactLocation=nil;bellyFenced=false }
            headFoundation = nil
            grab = HeadGrab(down:point,start:current.origin)
            sawPhysicalGrabButton = primaryDown()
            grabPose = shownPose
            _ = motion?.interrupt()
            scheduleFrames()
        case .leftMouseDragged, .leftMouseUp:
            guard var held = grab else { return }
            let candidate = held.position(for:point)
            grab = held
            if let candidate {
                let newOrigin = preview.placeDragged(candidate,pointer:point,final:event == .leftMouseUp)
                // Do not apply one screen's limits to a panel spanning a valid internal seam.
                motion?.followGrab(to:newOrigin)
            }
            if event == .leftMouseUp { endGrab() }
        default: break
        }
    }

    private func endGrab() {
        guard grab != nil else { return }
        grab = nil
        sawPhysicalGrabButton = false
        grabPose = nil
        preview.cancelPointerSequence()
        if let limits = preview.travelLimits {
            motion?.updateLimits(limits, at:now(), resizedOrigin:preview.origin)
            if let origin=motion?.appearance.origin { preview.move(to:origin) }
        }
        scheduleFrames()
    }

    /// Native window events only. Double-click dragging is independent of background listening.
    /// Local belly press remains available without a user-facing session or a global event monitor.
    private func enableLocalPointer() {
        preview.setDragHandler { [weak self] snapshot, location in
            guard let self, self.mode == nil, self.preview.isVisible, !self.isSleeping, !self.fullyPassThrough else { return }
            let hit = location.flatMap{self.preview.localBellyEvidence($0,continuing:self.bellyID != nil)}
            if self.session.generation == nil {
                guard snapshot.contact != nil, hit != nil else { return }
                _ = self.session.start()
            }
            if let generation=self.session.generation, self.receive(snapshot,generation:generation,bellyHit:hit?.horizontal,bellyPoint:hit?.point) {
                self.dragContactLocation = snapshot.contact == nil ? nil : location
            }
        }
    }

    private func beginSession(_ mode: Mode) -> UInt64 {
        invalidatePlay();bellyFenced=false
        if !preview.isVisible { preview.show() }
        statistics = TouchStatistics()
        didObserveFrames = false
        self.mode = mode
        cooldownMoon.reset()
        previewAt=nil; inflationAt=nil
        if mode == .raw {
            approach.reset();rawContactPresent = false; rawMustLift = false
            preview.setBackgroundGrip()
            leftHead = 0; retention.reset(); lastProgressUI = -.infinity
            rawRouteFailures.removeAll();rawPauseFrames=0
            rawFingerFrames=0; rawOutsideFrames=0; rawOccludedFrames=0; rawPressedFrames=0
            rawLiftFenceFrames=0; rawHeadHitFrames=0; rawEndingFrames=0; rawCancelFrames=0
            rawContactStarts = 0
            rawHeadAccepted = 0; rawBellyAccepted = 0
            recentInput = RawTouchDigest()
            foreheadContacts = 0
            recognizedStrokes = 0
            rawAwaitingStroke = false
            noteRawTouch(Self.waitingHint)
        }
        status = "Running · \(mode.rawValue)"
        updateControls()
        return session.start(collectingStrokeDiagnostics: mode == .raw)
    }

    @discardableResult
    private func receive(_ snapshot: TouchSnapshot, generation: UInt64, bellyHit: Double?, bellyPoint:SIMD3<Float>? = nil) -> Bool {
        guard !discardingInput else{return false}
        let allowed = bellyHit != nil && !fullyPassThrough && !isSleeping && grab==nil && !happiness.hasActiveContact &&
            inflationAt==nil && previewAt==nil && (mode != .raw || (!rawMustLift && !primaryDown() && !preview.nativeOwner))
        let wasBelly = bellyID != nil
        if let c=snapshot.contact {
            if !allowed || (bellyID != nil && bellyID != c.identity) {bellyFenced=true;bellyID=nil;bellyPlay.cancel()}
            if !bellyFenced && bellyID == nil && allowed {
                preview.cancelFin()
                _ = preview.updateEyeFollow(at: now(), allowed: false)
                bellyID = c.identity
            }
        }
        let owns=bellyID != nil && !bellyFenced && allowed
        let bellyRequest=bellyPlay.consume(snapshot,isVisibleBelly:owns,surfacePoint:bellyPoint.map{SIMD3<Double>($0)},nativeButton:mode==nil)
        if mode == .raw {
            let nowAtInput=now()
            let fresh=(-0.002...0.15).contains(nowAtInput-snapshot.uptime)
            let valid=owns && fresh && !rawMustLift && !preview.nativeOwner && !primaryDown()
            let before=bellyTickle.seconds
            bellyTickle.consume(snapshot,verifiedRaw:valid,surface:bellyPoint)
            let eligible=valid && trackpad.enabled && (-0.001...0.090).contains(nowAtInput-snapshot.uptime)
                && NSEvent.pressedMouseButtons==0 && !(bellyTickle.awardTime.map { nowAtInput-$0<BellyTickleSession.feedbackWindow } ?? false)
            if let beat=bellyBeats.take(snapshot,verified:eligible,onset:bellyRequest,
                    earned:bellyTickle.seconds>before,seconds:bellyTickle.seconds,turns:bellyTickle.turns) {
                // Revalidate only the (at most six) actual opportunities, not each render
                // tick, against fresh frontmost mesh and native window ownership.
                if preview.routedBellyPatch(preview.pointerEvidence,continuing:true) != nil,
                   trackpad.requestBellyBeat(beat,at:now(),active:NSApp.isActive,sampleTime:snapshot.uptime) {
                    refreshFeedbackLabel();statistics.recordHapticRequest(.relaxed,appIsActive:NSApp.isActive)
                } else { bellyBeats.pause() }
            }
        }
        if let end=snapshot.end {bellyID=nil;bellyFenced=end != .released}
        guard session.receive(
                snapshot, in: generation, isWithinPettingRegion: owns, hitHorizontal: bellyHit ?? 0)
        else { return false }
        if mode == .raw, !wasBelly, owns, snapshot.contact != nil, session.hasActiveContact {
            rawBellyAccepted += 1
            motion?.beginPetting(at: now(), sigh: &idleSigh)
        }
        if mode == .raw && !didObserveFrames {
            didObserveFrames = true
            let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
            log.notice("First snapshot received, app active=\(frontmost == ProcessInfo.processInfo.processIdentifier)")
        }
        statistics.add(snapshot, appIsActive: NSApp.isActive)
        if simulateLossOnNextContact, snapshot.contact != nil {
            simulateLossOnNextContact = false
            discardingInput = true
            log.notice("Simulated stream loss after accepted contact")
            updateControls()
        }
        if session.hasActiveContact || (mode == .raw && snapshot.contact != nil) {
            needsTouchUpdates = true
            scheduleFrames()
        }
        return true
    }

    @objc private func frame() {
        advanceFrame(at: now())
    }

    private func advanceFrame(at uptime: TimeInterval, beatSample:TouchSnapshot?=nil) {
        if mode == .raw, recentInput.due(at:uptime), let metrics = currentInputDigest {
            recentInput.record(metrics, at:uptime)
        }
        if launchPlacementFrames > 0 { finishLaunchPlacement() }
        if grab != nil, sawPhysicalGrabButton, !primaryDown() { endGrab() }
        guard let previous = motion?.appearance else { return }
        // Existing native sequences still require an immediate ownership audit.
        // An idle aperture is solved just once below, on the frame actually displayed.
        if preview.nativeOwner { preview.refreshPointerRouting() }
        let livePointer=(mode == .raw && (rawContactPresent || happiness.hasActiveContact)) ? preview.pointerEvidence : nil
        if mode == .raw, rawContactPresent, !rawMustLift, let pointer=livePointer, !pointer.available,
           primaryDown() || !freeApproachOutside(pointer) {
            rawMustLift=true;interruptRawGesture(at:uptime);showRhythm()
        }
        if mode == .raw, happiness.hasActiveContact, let pointer=livePointer {
            let hit=pointer.hit.rubSurface,point=pointer.local,down=primaryDown()
            if down || (retention.resolve(hit,point:point,at:uptime,scale:preview.displayScale)==nil
                && !retention.waitOnEdge(hit,point:point,at:uptime,scale:preview.displayScale)) {
                if !down && hit.pettingHead==nil {leftHead+=1}
                retention.close();happiness.cancel(at:uptime);showRhythm()
                rawAwaitingStroke = false
                noteRawTouch("Left the forehead or pressed. Lift to retry.")
            }
        }
        var headPose = happiness.advance(at:uptime)
        var showingPreview=false
        var modelScale = 1.0
        var happyElapsed: Double?
        if let start = inflationAt {
            let age = uptime - start
            if age >= eggVariant.visualDuration {
                inflationAt = nil
                if bubblesEnabled {cooldownMoon.completed(at:uptime)}
            }
            else { modelScale = eggVariant.scale(at: age); happyElapsed = age }
        }
        if let start=previewAt{
            let e=uptime-start
            if e>=0 && e<previewVariant.visualDuration {
                showingPreview=true;headPose=previewVariant.previewPose(at:e,toward:0.7)
                modelScale=previewVariant.scale(at:e); happyElapsed=e
            }else if e>=previewVariant.visualDuration{previewAt=nil;updateControls()}
        }
        if (mode == .raw || happiness.celebrationCooldownRemaining(at:uptime)>0 || moodShowingDeadline) && uptime-lastProgressUI>=0.25 {lastProgressUI=uptime;showRhythm()}

        let cooldown=happiness.celebrationCooldownRemaining(at:uptime)
        if !showingPreview, happyElapsed==nil, cooldown==0 || happiness.presentation.pending,
           mode == .raw, happiness.hasActiveContact {
            let f=happiness.rubFeedback(at:uptime)
            let early=(f.phase == .contact || f.phase == .moving || f.phase == .returnSuggested)
            let dt=min(0.12,max(0,uptime-attentionFrame))
            attentionLevel += ((early ? 1.0 : 0.0)-attentionLevel)*(1-exp(-dt/0.10))
            headPose=RubBubbleCue.attentive(headPose,amount:attentionLevel)
            headPose=HeadMoodCues.affectionate(base:headPose,seconds:happiness.qualifyingSeconds)
            if happiness.presentation.pending, let earned = happiness.celebrationBeganAt {
                // Local accents share the original live rhythm; the large transform does not.
                let accent = HeadRhythmTimeline.pose(at: uptime - earned, toward: 0)
                headPose = DesktopMotion.composing(headPose, .init(
                    finDeflection: accent.finDeflection * 0.8, eyelidClosure: accent.eyelidClosure * 0.45))
            }
        }

        if !happiness.hasActiveContact || cooldown>0 {attentionLevel=0}
        attentionFrame=uptime
        let isWithinPettingRegion: Bool
        if session.hasActiveContact {
            switch mode {
            case .raw:
                if let evidence=livePointer,preview.routedBellyPatch(evidence,continuing:bellyID != nil) != nil {
                    isWithinPettingRegion = !bellyEdge.paused || bellyEdge.recent(uptime)
                } else if let e=livePointer,e.available,!e.paused,!rawMustLift,!primaryDown(),!preview.nativeOwner,
                          bellyEdge.mayPause(bellyID,at:e.local,time:uptime,scale:preview.displayScale,
                            near:BellyCheekPatch.nearEdge(e.hit,e.bellyPoint)) {
                    isWithinPettingRegion=true;suspendBellyCues()
                } else {isWithinPettingRegion=false}
            case nil: isWithinPettingRegion = dragContactLocation.map{preview.localBellyEvidence($0,continuing:bellyID != nil) != nil} ?? false
            }
        } else {
            isWithinPettingRegion = false
        }
        // A stationary mouse drag sends no new events. The injected loss
        // deliberately exercises the same watchdog as background input.
        if bellyID != nil && (!isWithinPettingRegion || (mode == .raw && (rawMustLift || primaryDown()))) {
            bellyID=nil;bellyFenced=true;bellyPlay.cancel();bellyEdge.reset();suspendBellyCues()
            if mode == .raw,livePointer?.available == true,!rawMustLift,!primaryDown(),!preview.nativeOwner {
                bellyTickle.leaveVisiblePatch(at:uptime)
                if bellyTickle.hasHandoff || bellyTickle.frame(at:uptime) != .rest {
                    session.quarantineCurrentContact(at:uptime)
                }
            } else {bellyTickle.interrupt()}
        }
        updateRubBubble(at:uptime,pointer:livePointer,liveBelly:mode == .raw && !bellyEdge.paused && isWithinPettingRegion && bellyID != nil && !bellyFenced)
        let frame = session.frame(
            at: uptime,
            monitoringContactTimeout: mode == .raw || discardingInput,
            isWithinPettingRegion: isWithinPettingRegion,
            allowsContactFeedback: false, // elastic belly only asks on a fresh physical motion sample
            preservesConsumerOnContactGap: mode == .raw && !discardingInput
        )
        if mode != nil {
            statistics.recordFrame(at: uptime, frame)
        }
        // Never gate the new owner on an older gesture's generic release tail.
        // Edge grace keeps the current contact, but cannot itself start one.
        let headHeld = mode == .raw && happiness.hasActiveContact
        let petting = headHeld || (mode == .raw && bellyID != nil && !bellyFenced && session.hasActiveContact)
        let headBusy = showingPreview || headHeld || inflationAt != nil
        if !headBusy || petting { headFoundation = nil }
        else if headFoundation == nil { headFoundation = previous.pose; _ = motion?.interrupt() }
        let fin=preview.finFrame(at:uptime)
        let belly=bellyPlay.pose(at:uptime)
        let tickle = bellyTickle.displayedFrame(at: uptime,
            protectingContact: headHeld || (petting && bellyTickle.cooling(at: uptime)))
        let canTease = !tickle.isRevealing && tickle.anchor==nil && grab==nil && !headBusy && !rawMustLift && !preview.nativeOwner && !preview.clickedEyeActive &&
            bellyID==nil && belly == .rest && fin == .neutral && !primaryDown() && NSEvent.pressedMouseButtons==0 &&
            !fullyPassThrough && !isSleeping && !discardingInput
        let tease=preview.teaseFrame(&nosePlay,at:uptime,allowed:canTease)
        let follow=preview.updateEyeFollow(at:uptime,allowed: !isSleeping && !fullyPassThrough && grab==nil && !headBusy && !session.hasActiveContact && happyElapsed==nil)
        let eye=preview.eyeTouchFrame(at:uptime)
        let nativeSkin=preview.skinFrame(at:uptime)
        let sculpt=RawBellySculpt.field(native:nativeSkin,belly:belly,raw:mode == .raw)
        var play=PetPlayFrame(belly:belly,fin:fin,nose:tease,eye:eye,skin:sculpt)
        play.tickle=tickle
        // A native skin press is an overlay, not a replacement for the autonomous pose.
        // Only exclusive gestures may freeze the displayed base; keep a pressed skin
        // target in reach without stopping fins, breathing, blinks or the action clock.
        // The earned belly offer owns its base pose too. Its authored fin, eye,
        // inflation and breathing animation continues without an unrelated idle drift
        // displacing the captured patch before the long-rub celebration.
        let bellyOwnsPose = !tickle.yieldsToIdle && (tickle.anchor != nil || tickle.isRevealing)
        let playOwnsPose = bellyOwnsPose || preview.hasEyePress || preview.hasFinPress || nosePlay.awaitingReturn ||
            fin != .neutral || tease.active || eye != .rest
        let playBusy = playOwnsPose || preview.nativeOwner || play != .rest
        if !playOwnsPose || petting { playFoundation = nil }
        else if playFoundation == nil { playFoundation = previous.pose; _ = motion?.interrupt() }
        let ownerPose = grabPose ?? headFoundation ?? playFoundation
        let wasIdle = motion?.activity == .idle
        motion?.advance(at: uptime, contactPose: ownerPose, skinHeld: preview.holdsSkinPress, petting: petting)
        // One geometry query at autonomous departure, not on every frame or finger.
        // Never change a manual drop, an active stroke, or an in-flight trajectory.
        if wasIdle, motion?.activity == .swim, mode == .raw, !fullyPassThrough,
           let blockers = preview.swimObstacles() {
            motion?.avoidSealedLanding(size: preview.panelSize, above: blockers) { preview.pettingFootprint() }
        }
        if let activity = motion?.activity, let appearance = motion?.appearance {
            let freeForSigh = !headBusy && !playBusy && !session.hasActiveContact && bellyID == nil
                && !preview.holdsSkinPress && grab == nil && frame.gesture == .idle
                && happyElapsed == nil && headPose == .rest && !discardingInput && !isSleeping
            let sigh = idleSigh.sample(at: uptime, activity: activity, free: freeForSigh,
                                       reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            if appearance.origin != previous.origin { preview.move(to: appearance.origin) }
            let body = headPose == .rest || grab != nil ? appearance.pose : DesktopMotion.composing(appearance.pose, headPose)
            let moment = grab == nil ? happyElapsed : nil
            let variant=showingPreview ? previewVariant:eggVariant
            let baseBreath = moment.map { elapsed -> ExhaleBodyFrame in
                var egg = variant.body(at: elapsed)
                if variant == .exhale, !showingPreview {
                    // A released sigh or mid-swim tilt must not snap to neutral on frame zero.
                    let edge = min(elapsed, variant.visualDuration - elapsed)
                    egg.inheritIdleShape = Float(1 - DesktopMotion.ease(DesktopMotion.unit(edge / 0.32)))
                }
                return appearance.idleBody.underlaying(egg, modelScale: modelScale)
            } ?? appearance.idleBody
            var breath = tickle.body(tease.body(over:baseBreath))
            var pose:PetPose
            if let moment {pose=variant.face(base:breath.pose(base:body),elapsed:moment)}
            else if grab==nil && !petting && frame.gesture == .idle {
                pose=HeadMoodCues.resting(base:body,remaining:cooldown,variant:eggVariant)
            } else {pose=body}
            pose=tease.face(over:belly.blending(into:pose))
            pose=tickle.face(eye.face(over:pose))
            var mouth = variant == .exhale ? (moment.map {HeadEggExhaleMouth.pose(base:appearance.mouth,elapsed:$0)} ?? appearance.mouth) : appearance.mouth
            mouth=BellySquishSurface.mouth(belly,over:mouth)
            mouth.pout=max(mouth.pout,tease.pout)
            mouth.opening=max(mouth.opening,tease.opening,tickle.open)
            sigh.apply(pose: &pose, mouth: &mouth, body: &breath)
            var eyeLook=follow
            if fin != .neutral {eyeLook.x=Float(fin.gaze)}
            if tease.active {eyeLook=tease.look}
            if play != shownPlay || pose != shownPose || breath != shownBreath || shownModelScale != modelScale || appearance.displayHeading != previous.displayHeading
                || appearance.hoverX != previous.hoverX || shownMouth != mouth || shownEyeLook != eyeLook {
                preview.applyPose(pose, heading: appearance.displayHeading+eye.yaw, hoverX: appearance.hoverX, mouth: mouth, modelScale: modelScale, exhale: breath,eyeLook:eyeLook,play:play)
                if !showingPreview, let moment, moment > 0, let start = inflationAt, start != lastHeadShowStart {
                    lastHeadShowStart = start
                    headShowsStarted += 1
                    showRhythm()
                }
            }
            shownPlay=play
            shownEyeLook=eyeLook
            shownPose = pose
            shownBreath = breath
            shownModelScale = modelScale
            shownMouth = mouth
            preview.refreshPointerRouting(currentProof:livePointer)
        }
        if let lease=trackpad.egg {
            // Recheck after presenting the pose: do not request if that pose moved the forehead
            // out from under the cursor, contact ended, or a lifecycle handoff invalidated the token.
            let eventTime=now(), pointer=preview.pointerEvidence
            let live = matchedRhythm && mode == .raw && preview.isVisible && !isSleeping && !discardingInput
                && grab==nil && !primaryDown() && NSEvent.pressedMouseButtons==0 && pointer.available && retention.resolve(pointer.hit.rubSurface,point:pointer.local,at:eventTime,scale:preview.displayScale) != nil
                && happiness.isCelebrating && happiness.hasActiveContact && happiness.hasFreshRubMotion(at:eventTime)
                && happiness.celebrationGeneration==lease.key.egg && session.generation==lease.key.session
            if !lease.valid(lease.key,at:eventTime,motion:live){trackpad.cancelEgg("离区、节拍过期或动作已停");showRhythm()}
            else if let beatSample,let c=beatSample.contact,let generation=session.generation {
                let key=EggBeatLease.Key(session:generation,egg:happiness.celebrationGeneration,finger:c.identity)
                trackpad.submitEgg(key,at:eventTime,sample:beatSample.uptime,motion:live,active:NSApp.isActive)
                refreshFeedbackLabel();showRhythm()
            }
        }

        if frame.didLoseContact {
            if mode == .raw && !discardingInput {
                // An idle, coalesced, or dropped finger-end is not a terminated input stream.
                // Keep the same consumer; fence the abandoned finger until its physical lift.
                let wasPetting=happiness.hasActiveContact
                rawMustLift = rawContactPresent
                interruptRawGesture(at: uptime)
                if wasPetting {noteRawTouch("这次轻抚已中断。重新触到可见额头即可。")}
                log.notice("Single contact expired; background consumer retained")
            } else {
                finishSession(reason: discardingInput ? "simulated stream loss" : "contact timed out", unavailable: true)
            }
        }
        needsTouchUpdates = frame.needsUpdates || headBusy || grab != nil || playBusy || idleSigh.isPlaying
        scheduleFrames()
    }

    private func scheduleFrames() {
        guard let motion else { return }
        let rate = motion.activity == .idle && !needsTouchUpdates ? 24.0 : 60.0
        let interval = 1 / rate
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let timer = Timer(
            timeInterval: interval, target: self, selector: #selector(frame), userInfo: nil, repeats: true)
        timer.tolerance = interval * 0.18
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func beginMotionIfReady() {
        guard motion == nil, !isSleeping, !NSApp.isHidden, preview.isVisible, preview.modelStatus == .ready,
            let limits = preview.travelLimits
        else { return }
        let initial = DesktopMotion(origin: preview.origin, limits: limits, at: now())
        motion = initial
        preview.applyPose(initial.appearance.pose, heading: initial.appearance.displayHeading)
        if mode == nil { enableLocalPointer() }
        preview.move(to: initial.appearance.origin)
        scheduleFrames()
    }

    private func resetMotion() {
        idleSigh.reset()
        invalidatePlay();shownPlay = .rest
        clearRubVisual();cooldownMoon.reset();attentionLevel=0

        previewAt=nil;inflationAt=nil;shownBreath = .neutral;shownModelScale=1;shownMouth = .rest;retention.close();trackpad.cancelEgg("重置");showRhythm()
        timer?.invalidate()
        timer = nil
        motion = nil
        needsTouchUpdates = false
        session.resetVisualState()
        happiness.reset(at:now())
        rawBeganOnHead = nil; headFoundation = nil; grab = nil; grabPose = nil; shownPose = .rest
        _=preview.updateEyeFollow(at:now(),allowed:false);shownEyeLook = .zero
        preview.applyPose(.rest)
    }

    private func finishSession(reason: String, unavailable: Bool = false, preserveLaunchPlacement: Bool = false) {
        cancelPendingRawStart()
        if !preserveLaunchPlacement { launchPlacementFrames = 0 }
        invalidatePlay();bellyFenced=false;preview.cancelPointerSequence()
        recoveryGeneration += 1
        clearRubVisual();cooldownMoon.reset();attentionLevel=0

        trackpad.cancelEgg(reason);retention.close();showRhythm()
        _=preview.updateEyeFollow(at:now(),allowed:false)
        guard let mode else {
            endGrab();session.stop();dragContactLocation=nil
            return
        }
        inflationAt = nil
        endGrab()
        happiness.reset(at:now())
        rawBeganOnHead = nil; headFoundation = nil
        rawContactPresent = false; rawMustLift = false
        self.mode = nil
        session.stop()
        dragContactLocation = nil
        simulateLossOnNextContact = false
        discardingInput = false
        if mode == .raw {
            log.notice("Raw gate summary: \(self.rawGateSummary, privacy: .public) · 首次落指 \(self.rawContactStarts) · 前额接住 \(self.foreheadContacts) · 识别往返 \(self.recognizedStrokes)")
            let reasons=rawRouteFailures.sorted{$0.key.rawValue<$1.key.rawValue}.map{"\($0.key.rawValue)=\($0.value)"}.joined(separator:" ")
            log.notice("Raw rejected route details: \(reasons, privacy:.public) passThrough=\(self.rawPauseFrames)")
            rawInput?.stop()
        }
        if !isSleeping && preview.isVisible { enableLocalPointer() }
        status = unavailable ? "Input Unavailable" : "Off"
        let summary = "\(mode.rawValue), \(reason), \(statistics.summary)"
        let strokeSummary = session.strokeDiagnostics?.summary
        previousSummary = [strokeSummary, summary].compactMap { $0 }.joined(separator: "\n\n")
        log.notice("Stopped, consumers=0, \(summary, privacy: .public)")
        if let strokeSummary {
            let singleLineSummary = strokeSummary.replacingOccurrences(of: "\n", with: "; ")
            log.notice("Background stroke diagnostics: \(singleLineSummary, privacy: .public)")
        }
        updateControls()
    }

    @objc private func stopPetting() {
        guard rawInput != nil else{return}
        backgroundIntent.choose(false,in:displayPreferences)
        finishSession(reason: "user stopped")
        if waitingForPrior { restorePreferredRawIfReady() }
        updateControls()
    }

    @objc private func armInputLoss() {
        simulateLossOnNextContact = mode != nil
        updateControls()
    }

    @objc private func toggleHaptics() {
        trackpad.setEnabled(hapticsButton.state == .on)
        displayPreferences.set(trackpad.enabled, forKey: TrackpadFeedback.preferenceKey)
        updateControls()
    }

    @objc private func testFeedback() {
        guard !isSleeping, trackpad.enabled else { return }
        if trackpad.request(.test, at: now(), active: NSApp.isActive) {
            refreshFeedbackLabel()
        } else {
            feedbackLabel.stringValue = "Too soon. Wait a moment before testing again."
        }
    }

    private func refreshFeedbackLabel() {
        if let last = trackpad.last {
            feedbackLabel.stringValue = "Last request: " + last
        } else {
            feedbackLabel.stringValue = trackpad.enabled ? "No feedback requested yet." : "Feedback off. Enable to test."
        }
    }

    @objc private func togglePufferfish() {
        if waitingForPrior {
            guard !previousTrialOpen else{statusLabel.stringValue="请先用旧实验菜单 Quit PuffPuff，再点这里。";return}
            cancelPendingRawStart()
            waitingForPrior=false;preview.show();updateControls();return
        }
        if preview.isVisible {
            backgroundIntent.armForVisibleCycle()
            finishSession(reason: "window hidden")
            resetMotion()
            preview.hide()
            log.notice("Pufferfish hidden")
        } else {
            preview.show()
            log.notice("Pufferfish shown")
        }
        updateControls()
    }

    @objc private func deviceWillSleep() {
        isSleeping = true
        backgroundIntent.armForVisibleCycle()
        finishSession(reason: "system sleep")
        resetMotion()
        status = "Off"
        updateControls()
    }

    @objc private func deviceDidWake() {
        isSleeping = false
        updateControls()
        beginMotionIfReady()
        restorePreferredRawIfReady()
    }

    private var currentInputDigest: RawTouchDigest.Metrics? {
        guard mode == .raw, let source=rawInput?.deliveryCounts else {return nil}
        return .init(source:source, finger:rawFingerFrames, off:rawOutsideFrames,
                     obstruction:rawOccludedFrames, pass:rawPauseFrames, button:rawPressedFrames,
                     fence:rawLiftFenceFrames, head:rawHeadAccepted, belly:rawBellyAccepted,
                     cancel:rawCancelFrames, lift:rawEndingFrames, upper:rawRouteFailures[.aboveRenderer] ?? 0,
                     native:rawRouteFailures[.nativeReceiver] ?? 0,
                     uncertain:(rawRouteFailures[.screenList] ?? 0) + (rawRouteFailures[.unconfirmedFrame] ?? 0),
                     mustLift:rawMustLift)
    }

    @objc private func showInputDigest() {
        let alert=NSAlert()
        alert.messageText="抚摸诊断"
        if let current=currentInputDigest {
            let data=current.source
            let text="监听登记：\(data.registered ? "是" : "否")　待全部抬起：\(data.waiting ? "是" : "否")\n"
                + "收到 \(data.batches) 批，转交 \(data.emitted) 次，等待时忽略单指 \(data.blocked) 批。\n"
                + "已接住：额头 \(current.head) 次，肚皮 \(current.belly) 次。\n"
                + "窗口拦截 \(current.obstruction) 帧，等待抬指 \(current.fence) 帧。\n\n"
                + "这是本次会话的累计值，监听登记不代表设备一直在发送。"
            alert.informativeText=text + "\n可把最近约 30 秒的分段计数写到本机日志，不含位置、轨迹或触点身份。"
            let lines=recentInput.lines(current,at:now())
            alert.addButton(withTitle:"关闭")
            alert.addButton(withTitle:"写入本机日志")
            if case .covered = preview.checkDisplayedTargets() {
                alert.informativeText += "\n额头或肚皮未通过窗口遮挡检查。可手动尝试附近的位置。"
                alert.addButton(withTitle:"移到可抚摸位置")
            }
            NSApp.activate()
            let choice = alert.runModal()
            if choice == .alertThirdButtonReturn {
                requestRecovery()
            } else if choice == .alertSecondButtonReturn {
                for line in lines {log.notice("Input digest: \(line,privacy:.public)")}
            }
        } else {
            alert.informativeText="当前没有可用的后台抚摸统计。请检查互动设置。"
            NSApp.activate()
            alert.runModal()
        }
    }

    @objc private func showDiagnostics() {
        let alert = NSAlert()
        alert.messageText = "PuffPuff Diagnostics"
        let headSummary = "Head mood: \(happiness.stage); raw starts this session: \(rawContactStarts); eligible forehead starts: \(foreheadContacts); stroke starts recognized: \(recognizedStrokes)"
        let current =
            mode == nil
            ? "No active input consumer"
            : [session.strokeDiagnostics?.summary, statistics.summary, headSummary].compactMap { $0 }.joined(separator: "\n\n")
        alert.informativeText = "\(status)\n\(trackpad.summary)\n\(current)\n\nLast session\n\(previousSummary ?? "None")"
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
