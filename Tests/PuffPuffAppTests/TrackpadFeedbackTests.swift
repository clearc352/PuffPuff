import AppKit
import Testing
@testable import PuffPuffApp

@MainActor
struct TrackpadFeedbackTests {
    @Test func aTestUsesTheSameMainThreadOnsetPatternAndNeverArmsItself() {
        var patterns: [NSHapticFeedbackManager.FeedbackPattern] = []
        var output = TrackpadFeedback(enabled: false) { pattern in
            #expect(Thread.isMainThread)
            patterns.append(pattern)
        }
        let sent12 = output.request(.test, at: 2, active: true)
        #expect(!sent12)
        output.setEnabled(true)
        #expect(patterns.isEmpty)
        let sent15 = output.request(.test, at: 2, active: true)
        #expect(sent15)
        let sent16 = output.request(.stroke, at: 3, active: false, sampleTime: 2.999)
        #expect(sent16)
        #expect(patterns == [.alignment, .alignment])
        #expect(output.foreground == 1 && output.background == 1)
        #expect(output.last == "stroke start · background")
    }

    @Test func sharedGateIncludesManualTestMoodAndBellyAndSurvivesToggling() {
        var patterns: [NSHapticFeedbackManager.FeedbackPattern] = []
        var output = TrackpadFeedback(enabled: true) { patterns.append($0) }
        let sent25 = output.request(.stroke, at: 10, active: false, sampleTime: 10)
        #expect(sent25)
        for source in TrackpadFeedback.Source.allCases {
            let sent27 = output.request(source, at: 10.699, active: true)
            #expect(!sent27)
        }
        output.setEnabled(false); output.setEnabled(true)
        let sent30 = output.request(.test, at: 10.699, active: true)
        #expect(!sent30)
        let sent31 = output.request(.stage, at: 10.701, active: false)
        #expect(sent31)
        let sent32 = output.request(.belly, at: 11.405, active: true)
        #expect(sent32)
        #expect(patterns == [.alignment, .levelChange, .generic])
        #expect(output.counts[.test] == nil && output.foreground == 1 && output.background == 2)
    }

    @Test func crescendoShortensOnlyHeadToHeadAndFreshApex() {
        var calls=0
        var out=TrackpadFeedback(enabled:true,crescendo:true){_ in calls+=1}
        let admitted48 = out.request(.test,at:2,active:true)
        #expect(admitted48)
        let admitted49 = out.request(.stroke,at:2.55,active:false,sampleTime:2.55)
        #expect(!admitted49)
        let admitted50 = out.request(.stroke,at:2.71,active:false,sampleTime:2.71)
        #expect(admitted50)
        let admitted51 = out.request(.continued,at:3.12,active:false,sampleTime:3.12)
        #expect(!admitted51)
        let admitted52 = out.request(.continued,at:3.16,active:false,sampleTime:3.16)
        #expect(admitted52)
        let admitted53 = out.request(.belly,at:3.7,active:false)
        #expect(!admitted53)
        let admitted54 = out.request(.test,at:3.7,active:true)
        #expect(!admitted54)
        let key=EggBeatLease.Key(session:1,egg:1,finger:7)
        out.newEgg(key,began:3.28,now:3.28,matched:true)
        #expect(out.egg == nil)
        out.newEgg(key,began:3.44,now:3.44,matched:true)
        out.submitEgg(key,at:3.44,sample:3.44,motion:true,active:false)
        #expect(out.eggRequests==[0])
        out.setEnabled(false)
        #expect(out.egg == nil && calls==4)
        out.setEnabled(true)
        let admitted64 = out.request(.continued,at:3.94,active:false,sampleTime:3.94)
        #expect(!admitted64)
        let admitted65 = out.request(.continued,at:4.30,active:false,sampleTime:3.80)
        #expect(!admitted65)
    }

    @Test func lateNonFiniteAndFutureEvidenceDoesNotRequestOnLaterFrames() {
        var calls = 0
        var output = TrackpadFeedback(enabled: true) { _ in calls += 1 }
        for stale in [1.879, 1, 2.2, .nan, .infinity] {
            let sent41 = output.request(.stroke, at: 2, active: true, sampleTime: stale)
            #expect(!sent41)
        }
        #expect(calls == 0 && output.last == nil)
        let sent44 = output.request(.test, at: .nan, active: true)
        #expect(!sent44)
        let sent45 = output.request(.stroke, at: 2, active: true, sampleTime: 1.91)
        #expect(sent45)
        #expect(calls == 1)
    }
}
