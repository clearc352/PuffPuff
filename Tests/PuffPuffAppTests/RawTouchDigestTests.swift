import Testing
@testable import PuffPuffApp

struct RawTouchDigestTests {
    private func sample(_ count:Int) -> RawTouchDigest.Metrics {
        let source = RawTouchDeliveryCounts(registered:true,batches:count,singles:count,multi:1,empty:0,
                                            emitted:1,waiting:true,blocked:count-1,terminal:1)
        return .init(source:source,finger:0,off:0,obstruction:0,pass:0,button:0,fence:0,head:0,belly:0,
                     cancel:1,lift:0,upper:0,native:0,uncertain:0,mustLift:true)
    }

    @Test func boundedWindowWithNoPerFrameOutput() {
        var digest=RawTouchDigest()
        for i in 1...50 {
            digest.record(sample(i),at:Double(i))
        }
        let rows=digest.lines(sample(56),at:50.5)
        #expect(rows.count==7)
        #expect(rows.first?.contains("registered=1 batches=56")==true)
        #expect(rows.last?.contains("batches=5 single=5 multi=0 empty=0 emitted=0 wait=1 held=5")==true)
        #expect(rows.allSatisfy{!$0.contains("id=") && !$0.contains("position") && !$0.contains("time=")})
    }

    @Test func longPauseAndNewGenerationDoNotReuseHistory() {
        var digest=RawTouchDigest()
        digest.record(sample(10),at:10)
        #expect(!digest.due(at:14.9))
        #expect(digest.due(at:15))
        #expect(digest.lines(sample(20),at:100).count==1)
        let reset=RawTouchDigest().lines(sample(1),at:102)
        #expect(reset.count==1)
        #expect(reset[0].contains("batches=1 "))
    }
}
