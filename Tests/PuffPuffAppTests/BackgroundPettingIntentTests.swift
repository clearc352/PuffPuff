import Foundation
import Testing
@testable import PuffPuffApp

private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    var values: [String:Bool] = [:]
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func object(forKey key: String) -> Any? { values[key] }
    override func bool(forKey key: String) -> Bool { values[key] ?? false }
}
struct BackgroundPettingIntentTests {
    @Test func freshPreferenceArmsOneStartOnlyWhenReady() {
        let d = MemoryDefaults()
        var intent = BackgroundPettingIntent(in:d)
        #expect(intent.enabled)
        let attempt1 = intent.takeStartIfReady(false); #expect(!attempt1)
        let attempt2 = intent.takeStartIfReady(true); #expect(attempt2)
        let attempt3 = intent.takeStartIfReady(true); #expect(!attempt3)
        #expect(d.values.isEmpty)
    }
    @Test func manualOffPersistsAcrossWakeAndRelaunch() {
        let d = MemoryDefaults()
        var intent = BackgroundPettingIntent(in:d)
        intent.choose(false,in:d);intent.armForVisibleCycle()
        let attempt4 = intent.takeStartIfReady(true); #expect(!attempt4)
        var relaunched = BackgroundPettingIntent(in:d)
        #expect(!relaunched.enabled)
        let attempt5 = relaunched.takeStartIfReady(true); #expect(!attempt5)
        relaunched.choose(true,in:d)
        let attempt6 = relaunched.takeStartIfReady(true); #expect(attempt6)
        let attempt7 = relaunched.takeStartIfReady(true); #expect(!attempt7)
        #expect(BackgroundPettingIntent(in:d).enabled)
        relaunched.armForVisibleCycle()
        let attempt8 = relaunched.takeStartIfReady(true); #expect(attempt8)
    }
    @Test func failedRegistrationUsesOnlyBoundedLaunchRetries() {
        let d = MemoryDefaults()
        var intent = BackgroundPettingIntent(in:d)
        let unsolicited = intent.retryFailedRegistration()
        #expect(unsolicited == nil)
        for delay in [Duration.milliseconds(250), .milliseconds(650), .milliseconds(1500)] {
            let start = intent.takeStartIfReady(true)
            #expect(start)
            let scheduled = intent.retryFailedRegistration()
            #expect(scheduled == delay)
            let duplicate = intent.retryFailedRegistration()
            #expect(duplicate == nil)
        }
        let last = intent.takeStartIfReady(true)
        #expect(last)
        let spent = intent.retryFailedRegistration()
        #expect(spent == nil)
        let extra = intent.takeStartIfReady(true)
        #expect(!extra)
        #expect(d.values.isEmpty)
    }

    @Test func savedChoiceAndExplicitRetryOverridePendingLaunch() {
        let d = MemoryDefaults()
        var intent = BackgroundPettingIntent(in:d)
        _ = intent.takeStartIfReady(true)
        _ = intent.retryFailedRegistration()
        intent.choose(false, in:d)
        let afterStop = intent.takeStartIfReady(true)
        #expect(!afterStop)
        let whileOff = intent.retryFailedRegistration()
        #expect(whileOff == nil)
        intent.choose(true, in:d)
        let explicit = intent.takeStartIfReady(true)
        #expect(explicit)
        let manualRepeat = intent.retryFailedRegistration()
        #expect(manualRepeat == nil)
        intent.armForVisibleCycle()
        _ = intent.takeStartIfReady(true)
        let nextCycle = intent.retryFailedRegistration()
        #expect(nextCycle == .milliseconds(250))
    }
}
