import Foundation
import Testing
@testable import PuffPuffApp

private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}

struct PetDisplayScaleTests {
    @Test func defaultAndUnsupportedPreferencesUse100AndCompactIsOptIn() {
        let defaults = MemoryDefaults()
        #expect(PetDisplayScale.saved(in: defaults) == .standard)
        defaults.set(125, forKey: PetDisplayScale.preferenceKey)
        #expect(PetDisplayScale.saved(in: defaults) == .standard)
        PetDisplayScale.compact.save(in: defaults)
        #expect(PetDisplayScale.saved(in: defaults) == .compact)
        PetDisplayScale.standard.save(in: defaults)
        #expect(PetDisplayScale.saved(in: defaults) == .standard)
        #expect(PetDisplayScale.compact.windowSize == CGSize(width: 240, height: 208))
        #expect(PetDisplayScale.standard.windowSize == CGSize(width: 300, height: 260))
    }

    @Test func orderedMenuAndPersistedValuesUseExactLogicalDimensions() {
        let defaults = MemoryDefaults()
        #expect(PetDisplayScale.allCases.map(\.rawValue) == [100, 80, 60, 40])
        for (scale, size) in zip(PetDisplayScale.allCases, [
            CGSize(width: 300, height: 260), CGSize(width: 240, height: 208),
            CGSize(width: 180, height: 156), CGSize(width: 120, height: 104)
        ]) {
            #expect(scale.windowSize == size)
            #expect(scale.title.contains("\(scale.rawValue)%"))
            scale.save(in: defaults)
            #expect(PetDisplayScale.saved(in: defaults) == scale)
        }
        for invalid: Any in ["80", 40.5, 20.0, true, 99, -40, [60]] {
            defaults.values[PetDisplayScale.preferenceKey] = invalid
            #expect(PetDisplayScale.saved(in: defaults) == .standard)
        }
    }

    @Test func retiredTwentyMigratesToFortyOnOpenAndStaysThereOnReopen() {
        let defaults=MemoryDefaults(), key=PetDisplayScale.preferenceKey
        defaults.set(20,forKey:key)
        #expect(PetDisplayScale(rawValue:20) == nil)
        #expect(PetDisplayScale.saved(in:defaults) == .mini)
        #expect(defaults.object(forKey:key) as? Int == 40)
        let reopened=MemoryDefaults(); reopened.values=defaults.values
        #expect(PetDisplayScale.saved(in:reopened) == .mini)
        for scale in PetDisplayScale.allCases {
            defaults.set(scale.rawValue,forKey:key)
            #expect(PetDisplayScale.saved(in:defaults)==scale)
            #expect(defaults.object(forKey:key) as? Int==scale.rawValue)
        }
    }

    @Test func everyPairKeepsItsCenterUnlessConstrainedByTheUsableDesktop() {
        for screen in [CGRect(x: 72, y: 100, width: 1180, height: 670),
                       CGRect(x: -1680, y: -500, width: 1500, height: 880)] {
            for from in PetDisplayScale.allCases { for to in PetDisplayScale.allCases {
                for u: CGFloat in [0, 0.5, 1] { for v: CGFloat in [0, 0.5, 1] {
                    let size = from.windowSize
                    let old = CGRect(x:screen.minX + u * (screen.width-size.width),
                                     y:screen.minY + v * (screen.height-size.height),
                                     width:size.width, height:size.height)
                    let next = to.frame(centeredOn:old, inside:screen)
                    #expect(next.size == to.windowSize && screen.contains(next))
                    #expect(next.midX == min(max(old.midX,screen.minX + next.width/2),screen.maxX-next.width/2))
                    #expect(next.midY == min(max(old.midY,screen.minY + next.height/2),screen.maxY-next.height/2))
                }}
            }}
        }
    }

    @Test func theSameCenterSurvivesRoundTripWithoutPositionalDrift() {
        let screen = CGRect(x: -1500, y: -200, width: 1400, height: 950)
        let original = CGRect(x: -1200, y: 20, width: 300, height: 260)
        var frame = original
        for _ in 0..<250 {
            frame = PetDisplayScale.compact.frame(centeredOn: frame, inside: screen)
            #expect(frame.midX == original.midX && frame.midY == original.midY)
            frame = PetDisplayScale.standard.frame(centeredOn: frame, inside: screen)
        }
        #expect(frame == original)
    }

    @Test func largerSizeClampsAtEveryCornerIncludingDockAndNegativeCoordinates() {
        for screen in [CGRect(x: 70, y: 100, width: 1300, height: 700), CGRect(x: -1750, y: -400, width: 1600, height: 840)] {
            for x in [screen.minX, screen.maxX-240] { for y in [screen.minY, screen.maxY-208] {
                let old = CGRect(x:x, y:y, width:240, height:208)
                let bigger = PetDisplayScale.standard.frame(centeredOn: old, inside: screen)
                #expect(screen.contains(bigger))
                #expect((x == screen.minX ? bigger.minX == screen.minX : bigger.maxX == screen.maxX))
                #expect((y == screen.minY ? bigger.minY == screen.minY : bigger.maxY == screen.maxY))
            }}
        }
    }

    @Test func activeSwimSettlesAtNewClampedAnchorWithNoJumpAndContactStaysInCharge() {
        let a = CGRect(x:0, y:50, width:1000, height:560), b=CGRect(x:0, y:50, width:1060, height:612)
        var timing=DesktopMotion.Timing()
        timing.peekWait = 500...501; timing.turnWait = 500...501; timing.swimWait = 1...1
        var m=DesktopMotion(origin: CGPoint(x:400,y:320), limits:a, at:0, timing:timing, seed:18)
        var t=0.0
        while t < 160 && m.activity != .swim { t += 1.0/30; m.advance(at:t,contactPose:nil) }
        #expect(m.activity == .swim)
        let anchor=CGPoint(x:455,y:362), old=m.appearance
        m.updateLimits(b, at:t, resizedOrigin:anchor)
        #expect(m.activity == .settle && m.appearance.origin == anchor && m.appearance.heading == old.heading)
        m.advance(at:t+0.04,contactPose:nil)
        #expect(m.appearance.origin == anchor)
        _ = m.interrupt()
        m.updateLimits(a, at:t+0.05, resizedOrigin:CGPoint(x:2000,y:2000))
        #expect(m.activity == .contact && m.appearance.origin == CGPoint(x:a.maxX,y:a.maxY))
    }
}
