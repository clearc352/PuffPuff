import AppKit
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

@MainActor struct BellyBeatOutputTests {
    @Test func softerTempoNeverChangesPresetOrShortensOtherSources() {
        var calls:[NSHapticFeedbackManager.FeedbackPattern]=[]
        var f=TrackpadFeedback(enabled:true,crescendo:true){calls.append($0)}
        let onset=f.requestBellyBeat(.onset,at:1,active:true,sampleTime:1)
        let tooSoon=f.requestBellyBeat(.slowPair,at:1.27,active:true,sampleTime:1.27)
        let ok=f.requestBellyBeat(.slowPair,at:1.46,active:true,sampleTime:1.46)
        let headBlocked=f.request(.stroke,at:1.81,active:false,sampleTime:1.81)
        let stale=f.requestBellyBeat(.rollingThree,at:2.1,active:false,sampleTime:1.90)
        let headOK=f.request(.stroke,at:2.18,active:false,sampleTime:2.18)
        let afterHead=f.requestBellyBeat(.rollingThree,at:2.52,active:false,sampleTime:2.52)
        f.setEnabled(false)
        let disabled=f.requestBellyBeat(.onset,at:4,active:true,sampleTime:4)
        #expect(onset && !tooSoon && ok && !headBlocked && !stale && headOK && !afterHead && !disabled)
        #expect(calls == [.generic,.generic,.alignment])
    }
}
