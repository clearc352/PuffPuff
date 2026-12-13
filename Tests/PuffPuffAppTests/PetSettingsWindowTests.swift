import AppKit
import Testing
@testable import PuffPuffApp

@MainActor private func settingsViews(_ v:NSView)->[NSView]{[v]+v.subviews.flatMap{settingsViews($0)}}
@MainActor private final class SettingsProbe: NSObject {
    var starts = 0
    let background = NSSwitch(), retry = NSButton(), feedback = NSSwitch(), bubble = NSSwitch()
    let rhythm = NSSwitch(), passThrough = NSSwitch()
    let status=NSTextField(labelWithString:"已显示"),mood=NSTextField(labelWithString:"自在游动")
    @objc func start(){starts+=1}
}
@MainActor struct PetSettingsWindowTests {
    private func fixture(raw:Bool,probe:SettingsProbe,onSize:@escaping(PetDisplayScale)->Void)->PetSettingsWindow {
        _ = NSApplication.shared
        let background=probe.background
        background.target=probe;background.action = #selector(SettingsProbe.start)
        probe.retry.title="重试";probe.retry.isHidden=true
        return PetSettingsWindow(raw:raw,status:probe.status,visible:NSButton(title:"隐藏河豚",target:nil,action:nil),
          background:background,retry:probe.retry,feedback:probe.feedback,rhythm:probe.rhythm,bubble:probe.bubble,
          passThrough:probe.passThrough,mood:probe.mood,diagnosticItems:[],sizeAction:onSize)
    }
    @Test func frontOrderIsScopedToTheRequestedSettingsWindow() throws {
        _ = NSApplication.shared
        let probe = SettingsProbe()
        let settings = fixture(raw: true, probe: probe) { _ in }
        let w = try #require(settings.window)
        #expect(!w.isVisible && w.level == .normal && w.canBecomeKey)
        #expect(w.delegate === settings)
        #expect(w.collectionBehavior.contains(.moveToActiveSpace))
        #expect(!w.collectionBehavior.contains(.canJoinAllSpaces))
        settings.display(.interaction)
        // Exercise all release paths without activating the test host or
        // sending system-wide keys to the user's foreground application.
        for name in [NSWindow.didResignKeyNotification, NSWindow.willMiniaturizeNotification,
                     NSWindow.willCloseNotification] {
            w.level = .floating
            NotificationCenter.default.post(name: name, object: w)
            #expect(w.level == .normal)
            #expect(settings.window === w && settings.selected == .interaction)
        }
        #expect(!w.isVisible && probe.starts == 0)
    }

    @Test func pageSwitchesAreNotSessionStartsAndSizeKeepsRealActions() throws {
        _ = NSApplication.shared
        let probe=SettingsProbe();var chosen:PetDisplayScale?
        let c=fixture(raw:true,probe:probe){chosen=$0}
        let w=try #require(c.window),root=try #require(w.contentView)
        #expect(!w.isVisible && w.level == .normal && w.parent==nil && w.sheetParent==nil)
        #expect(w.title=="PuffPuff 设置" && w.styleMask.contains(.closable))
        func button(_ title:String) throws->NSButton {
            try #require(settingsViews(root).compactMap{$0 as? NSButton}.first{$0.title==title})
        }
        let choices=settingsViews(root).compactMap{$0 as? SizeChoice}
        #expect(choices.map(\.tag).sorted() == [40,60,80,100])
        c.reflect(size:.mini);#expect(choices.filter{$0.state == .on}.map(\.tag)==[40])
        #expect(chosen == nil)
        try button("60%").performClick(nil)
        #expect(chosen == .small)
        try button("交互").performClick(nil);#expect(c.selected == .interaction)
        try button("关于").performClick(nil);try button("交互").performClick(nil)
        #expect(probe.starts==0);#expect(settingsViews(root).contains{$0===probe.background})
        probe.background.state = .on
        _ = probe.background.sendAction(probe.background.action,to:probe.background.target)
        #expect(probe.starts==1)
        try button("桌面").performClick(nil)
        #expect(choices.filter{$0.state == .on}.map(\.tag)==[60])
        #expect(settingsViews(root).contains{$0===probe.passThrough})
        #expect(c.bubbleExclusions.isEmpty)
    }
    @Test func compactAndDarkWindowsPreserveAllPagesWithoutExposingRawControlsInPublic() throws {
        _ = NSApplication.shared
        let probe=SettingsProbe(),c=fixture(raw:false,probe:probe){_ in}
        let w=try #require(c.window),root=try #require(w.contentView)
        for style in [NSAppearance.Name.aqua,.darkAqua] {
            w.appearance=NSAppearance(named:style)
            w.setContentSize(w.contentMinSize)
            for page in PetSettingsWindow.Section.allCases {
                c.display(page);root.layoutSubtreeIfNeeded()
                let views=settingsViews(root)
                let buttons=views.compactMap{$0 as? NSButton}
                #expect(!views.contains{$0===probe.background || $0===probe.retry || $0===probe.bubble || $0===probe.mood})
                #expect(!buttons.contains{$0.title=="许可" || $0.title=="抚摸指南"})
                let selected=buttons.filter { $0 is SettingsNavButton && $0.state == .on }
                #expect(selected.map(\.title)==[page.title])
                let viewport=try #require(settingsViews(root).compactMap{$0 as? NSScrollView}.first)
                let content=try #require(viewport.documentView)
                #expect(content.frame.width>350 && content.frame.height>60)
                #expect(abs(content.frame.width-viewport.contentView.bounds.width)<1.5)
            }
        }
        #expect(probe.starts==0)
    }
    @Test func menuReflectionUpdatesPreviewWithoutAnotherSelection() throws {
        _ = NSApplication.shared
        let probe=SettingsProbe();var actions=[PetDisplayScale]()
        let c=fixture(raw:true,probe:probe){actions.append($0)}
        let root=try #require(c.window?.contentView)
        let preview=try #require(settingsViews(root).compactMap{$0 as? PearlReef}.first)
        let sizes=settingsViews(root).compactMap{$0 as? SizeChoice}
        for size in PetDisplayScale.allCases {
            c.reflect(size:size)
            #expect(preview.scale==size)
            #expect(sizes.filter{$0.state == .on}.map(\.tag)==[size.rawValue])
        }
        #expect(actions.isEmpty)
        for size in PetDisplayScale.allCases {
            let button=try #require(sizes.first{$0.tag==size.rawValue})
            button.performClick(nil)
            #expect(preview.scale==size)
            #expect(sizes.filter{$0.state == .on}.map(\.tag)==[size.rawValue])
        }
        #expect(actions==PetDisplayScale.allCases)
    }
    @Test func controlsAlignAndRemainAccessibleWhenRetryAppears() throws {
        _ = NSApplication.shared
        let probe=SettingsProbe(),c=fixture(raw:true,probe:probe){_ in}
        let w=try #require(c.window),root=try #require(w.contentView)
        c.display(.interaction)
        for width in [548.0,608.0,860.0] {
            w.setContentSize(.init(width:width,height:462))
            for retry in [true,false] {
                probe.retry.isHidden = !retry
                probe.mood.stringValue = retry ? "后台抚摸暂不可用，可在交互页重试。" : "心情：满足了，眼皮有点沉 · 下次彩蛋最早 45 秒后"
                root.layoutSubtreeIfNeeded()
                let controls=settingsViews(root).compactMap{$0 as? NSSwitch}
                #expect(controls.count==4)
                let rects=controls.map{$0.convert($0.bounds,to:root)}
                #expect(rects.allSatisfy{$0.maxX <= width && $0.maxX >= width-70 && $0.width>24})
                #expect(abs((rects.map(\.maxX).max() ?? 0) - (rects.map(\.maxX).min() ?? 0))<2)
                #expect(probe.starts==0)
            }
        }
    }
}
