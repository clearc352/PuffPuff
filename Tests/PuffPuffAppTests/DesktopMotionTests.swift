import Foundation
import PuffPuffInteraction
import Testing

@testable import PuffPuffApp

struct DesktopMotionTests {
    private let limits = CGRect(x: -1200, y: -60, width: 900, height: 490)
    private let far = 1000.0...1000.0

    private func make(_ first: DesktopMotion.Activity, seed: UInt64 = 1, origin: CGPoint? = nil)
        -> DesktopMotion
    {
        let soon = 1.0...1.0
        let timing = DesktopMotion.Timing(
            peekWait: first == .peek ? soon : far,
            swimWait: first == .swim ? soon : far, turnWait: first == .turn ? soon : far,
            recoveryWait: 5...5, swimDuration: 2.8, turnDuration: 5)
        return DesktopMotion(
            origin: origin ?? limits.origin, limits: limits, at: 0, timing: timing, seed: seed)
    }

    @Test func independentRhythmsVaryWithoutDisplacingTheWindow() {
        var m = make(.idle)
        var peaks: [Double] = []
        var fins = 0.0
        var breaths = 0.0
        var last = PetPose.rest
        for i in 0...3000 {
            let t = Double(i) / 60
            m.advance(at: t, contactPose: nil)
            let pose = m.appearance.pose
            if pose.eyelidClosure > 0.5 && last.eyelidClosure <= 0.5 { peaks.append(t) }
            fins = max(fins, abs(pose.finDeflection))
            breaths = max(breaths, pose.breathing)
            last = pose
        }
        let intervals = zip(peaks, peaks.dropFirst()).map { $1 - $0 }
        #expect(peaks.count >= 5)
        #expect((intervals.max() ?? 0) - (intervals.min() ?? 0) > 0.6)
        #expect(fins > 0.18 && breaths > 0.99)
        #expect(m.appearance.origin == limits.origin && m.appearance.heading == 0)
    }

    @Test func automaticRoutesChooseAndCushionAllFourWallsRatherThanAnInjectedDirection() throws {
        for (start,wall) in [(CGPoint(x:limits.minX+71,y:limits.midY), SwimPath.Rail.left),
                             (CGPoint(x:limits.maxX-71,y:limits.midY), .right),
                             (CGPoint(x:limits.midX,y:limits.minY+71), .bottom),
                             (CGPoint(x:limits.midX,y:limits.maxY-71), .top)] {
            for seed in UInt64(0)..<12 {
                var rng=MotionRandom(seed:seed)
                let path=try #require(SwimPath.make(from:start,limits:limits,carrying:nil,random:&rng))
                #expect(path.rail == wall && path.point(0) == start)
                #expect(wall.distance(path.point(path.contact),limits)<0.00001)
                #expect(wall.distance(path.point(path.contact-0.001),limits)<0.002)
                #expect(wall.distance(path.point(path.contact+0.001),limits)<0.002)
                #expect((18.9...30.1).contains(wall.distance(path.point(1),limits)))
                let pts=(0...120).map {path.point(Double($0)/120)}
                #expect(pts.allSatisfy {limits.insetBy(dx:-0.001,dy:-0.001).contains($0)})
                #expect(zip(pts,pts.dropFirst()).allSatisfy {hypot($0.x-$1.x,$0.y-$1.y)<3})
            }
        }
    }

    @Test func firstIdleTripFindsWallFromDefaultAndCenterAndPatrolStaysInPeripheralBand() {
        // Origins, not model centres: the renderer/picker/panel are kept together. Includes a
        // left-hand monitor with a negative global origin and an unusually narrow usable frame.
        for screen in [CGRect(x:0,y:72,width:1440,height:796), CGRect(x:-1728,y:32,width:1728,height:1048),
                       CGRect(x:0,y:28,width:1024,height:714)] {
            for scale in [0.8,1.0] { for centered in [false,true] { for seed in UInt64(0)..<8 {
                let r=CGRect(x:screen.minX,y:screen.minY,width:screen.width-300*scale,height:screen.height-260*scale)
                let start=centered ? CGPoint(x:r.midX,y:r.midY) : CGPoint(x:r.maxX-24,y:r.minY+48)
                var m=DesktopMotion(origin:start,limits:r,at:0,seed:seed)
                var first:Double?, maxDepth=0.0, fastest=0.0, prev=start, boundsOK=true
                for i in 0..<2880 {
                    let t=Double(i)/24
                    m.advance(at:t,contactPose:nil)
                    let p=m.appearance.origin
                    let d=min(p.x-r.minX,r.maxX-p.x,p.y-r.minY,r.maxY-p.y)
                    if first == nil && d<0.35 {first=t}
                    if first != nil {maxDepth=max(maxDepth,d)}
                    boundsOK = boundsOK && d >= -0.001
                    fastest=max(fastest,hypot(p.x-prev.x,p.y-prev.y)*24);prev=p
                }
                #expect(boundsOK && (first ?? 999)<15)
                // Includes the separate 42 pt dance loop from a rebound up to 30 pt inland.
                #expect(maxDepth<73 && fastest<320)
            }}}
        }
    }

    @Test func dragDropKeepsTheChosenOriginThroughTheCalmPeriodThenSeeksFromThere() {
        let placed=CGPoint(x:limits.midX,y:limits.midY)
        var m=DesktopMotion(origin:limits.origin,limits:limits,at:0,seed:211)
        for k in 0...240 {m.advance(at:Double(k)/24,contactPose:nil)}
        _=m.interrupt();m.followGrab(to:placed)
        let held=m.appearance
        for k in 241...480 {m.advance(at:Double(k)/24,contactPose:.rest)}
        #expect(m.appearance.origin==placed && m.appearance.idleBody==held.idleBody)
        var first:Double?, hit:Double?
        for k in 481...1380 {
            let t=Double(k)/24
            m.advance(at:t,contactPose:nil)
            if m.appearance.origin != placed && first == nil {first=t}
            let p=m.appearance.origin
            if min(p.x-limits.minX,limits.maxX-p.x,p.y-limits.minY,limits.maxY-p.y)<0.35 && hit==nil {hit=t}
        }
        #expect((first ?? 0)-20 >= 8)
        #expect((hit ?? 100)-20 < 24)
    }

    @Test func reachUsesDisplayTransformNotWindowOverhangAndYieldsToTheInflatedEgg() {
        let idle=ExhaleBodyFrame(idlePitch:0.22,height:0.01,stretch:0.1,lateral:0.064,railLift:-0.04)
        let egg=HeadEggExhaleBody.frame(at:1.55)
        let initial=idle.underlaying(egg,modelScale:1)
        #expect(initial.axes==egg.axes && initial.pitch==egg.pitch && initial.lateral==idle.lateral)
        let middle=idle.underlaying(egg,modelScale:1.09)
        #expect(abs(middle.lateral-idle.lateral/2)<0.00001)
        let top=idle.underlaying(egg,modelScale:1.18)
        #expect(abs(top.lateral)<0.00001 && abs(top.railLift)<0.00001 && top.axes==egg.axes)
    }

    @Test func danceUsesAPreparationTwoAccentsAndShortBoundedArc() {
        for anchor in [limits.origin,CGPoint(x:limits.maxX,y:limits.maxY),CGPoint(x:limits.midX,y:limits.midY)] {
            for sign in [-1.0,1] {
                let dance=IdleDance(from:anchor,limits:limits,direction:sign)
                let p=dance.sample(0.14), f=dance.sample(0.26), tucked=dance.sample(0.46), second=dance.sample(0.71), end=dance.sample(1)
                #expect(p.heading*sign < -0.13 && abs(p.pose.lean)>0.25)
                #expect(f.pose.finDeflection>0.68 && tucked.pose.finDeflection < -0.4 && second.pose.finDeflection>0.58)
                #expect(hypot(tucked.point.x-anchor.x,tucked.point.y-anchor.y)>14)
                #expect(abs(end.heading-sign*2*Double.pi)<1e-8 && end.point==anchor && end.pose == .rest)
                for i in 0...120 {#expect(limits.insetBy(dx:-0.001,dy:-0.001).contains(dance.sample(Double(i)/120).point))}
            }
        }
    }

    @Test func aPeekIsNotASideDisplayAndAFullTurnIsNotAPeek() {
        for kind in [DesktopMotion.Activity.peek, .turn] {
            var m = make(kind)
            var maximum = 0.0
            var largestLean = 0.0
            for f in 0...380 {
                m.advance(at: Double(f) / 60, contactPose: nil)
                maximum = max(maximum, abs(m.appearance.heading))
                largestLean = max(largestLean, abs(m.appearance.pose.lean))
                if kind == .peek {#expect(m.appearance.origin == limits.origin)}
            }
            if kind == .peek {
                #expect((0.11...0.24).contains(maximum))
                #expect(largestLean > 0.5)
            } else {
                #expect(maximum > 6.25 && m.appearance.heading == 0)
            }
        }
    }

    @Test func swimsLeadWithFinsFollowACurveAndStopAtNewOriginAtAllFourCorners() {
        let corners = [
            limits.origin, CGPoint(x: limits.minX, y: limits.maxY),
            CGPoint(x: limits.maxX, y: limits.minY),
            CGPoint(x: limits.maxX, y: limits.maxY),
        ]
        for corner in corners {
            var m = make(.swim, origin: corner)
            m.advance(at: 1, contactPose: nil)
            #expect(m.activity == .swim)
            var samples: [CGPoint] = []
            var fin = 0.0
            for i in 1...168 {
                m.advance(at: 1 + Double(i) / 60, contactPose: nil)
                let pos = m.appearance.origin
                #expect((limits.minX - 0.000001...limits.maxX + 0.000001).contains(pos.x))
                #expect((limits.minY - 0.000001...limits.maxY + 0.000001).contains(pos.y))
                #expect(abs(m.appearance.heading) <= 0.63)
                if i < 25 {
                    #expect(pos == corner)
                    fin = max(fin, abs(m.appearance.pose.finDeflection))
                }
                samples.append(pos)
            }
            m.advance(at: 3.81, contactPose: nil)
            let end = m.appearance.origin
            let dx = end.x - corner.x
            let dy = end.y - corner.y
            let chord = hypot(dx, dy)
            let deviation =
                samples.map { abs(dx * ($0.y - corner.y) - dy * ($0.x - corner.x)) / chord }.max() ?? 0
            #expect((60.0...160.0).contains(chord))
            #expect(fin > 0.25 && deviation > 1)
            #expect(m.activity == .idle && m.appearance.heading == 0)
            m.advance(at: 4.6, contactPose: nil)
            #expect(m.appearance.origin == end)
        }
    }

    @Test func newLimitsAndInsufficientSpaceDiscardOldTrips() {
        var m = make(.swim)
        m.advance(at: 1, contactPose: nil)
        m.advance(at: 2.1, contactPose: nil)
        let reduced = CGRect(x: 500, y: 800, width: 0, height: 0)
        m.updateLimits(reduced, at: 2.1)
        for i in 0..<480 {
            m.advance(at: 2.1 + Double(i) / 60, contactPose: nil)
            #expect(m.appearance.origin == reduced.origin && m.activity != .swim)
        }
    }

    @Test func earlyAndLateSwimAndBothSidesCanBeInterruptedAndRetouchedDuringRecovery() {
        for kind in [DesktopMotion.Activity.swim, .turn, .peek] {
            for time in [1.22, 2.40, kind == .swim ? 3.60 : 1.70] {
                var m = make(kind)
                m.advance(at: 1, contactPose: nil)
                m.advance(at: time, contactPose: nil)
                let stop = m.appearance
                let first = m.interrupt()
                let again = m.interrupt()
                #expect(first && !again && m.appearance == stop)
                m.advance(at: time, contactPose: stop.pose)
                let finger = PetPose(eyelidClosure: 0.75, bellyCompression: 0.32)
                m.advance(at: time + 0.1, contactPose: finger)
                #expect(m.appearance.heading == stop.heading && m.appearance.origin == stop.origin)
                m.advance(at: time + 0.11, contactPose: finger, isReleasing: true)
                m.advance(at: time + 0.21, contactPose: finger, isReleasing: true)
                #expect(m.activity == .settle && m.appearance.pose.eyelidClosure >= 0.75)
                if abs(stop.heading) > 0.001 { #expect(m.appearance.heading != stop.heading) }
                let displayed = m.appearance
                let retouch = m.interrupt()
                #expect(retouch)
                m.advance(at: time + 0.21, contactPose: displayed.pose)
                #expect(m.appearance == displayed)
                m.advance(at: time + 0.3, contactPose: nil)
                m.advance(at: time + 2.1, contactPose: nil)
                #expect(m.activity == .idle && m.appearance.origin == stop.origin)
            }
        }
    }

    @Test func breathingUsesSamePhaseDuringTouchReleaseAndReturn() {
        var touched = make(.idle)
        var reference = make(.idle)
        var peak = 0.0
        var trough = 1.0
        for frame in 0...440 {
            let t = Double(frame) / 60
            reference.advance(at: t, contactPose: nil)
            if frame == 40 { _ = touched.interrupt() }
            let pose = (40..<220).contains(frame) ? PetPose(eyelidClosure: 0.7) : nil
            touched.advance(at: t, contactPose: pose, isReleasing: (200..<220).contains(frame))
            let breath = touched.appearance.pose.breathing
            #expect(abs(breath - reference.appearance.pose.breathing) < 0.000001)
            peak = max(peak, breath)
            trough = min(trough, breath)
        }
        #expect(peak - trough > 0.99)
    }

    @Test func holdingAcrossDeadlinesOrSuspendingTheRunLoopNeverQueuesActions() {
        var m = make(.turn)
        m.advance(at: 0.5, contactPose: nil)
        _ = m.interrupt()
        for i in 1...75 { m.advance(at: Double(i), contactPose: .rest) }
        m.advance(at: 75.1, contactPose: nil)
        m.advance(at: 76, contactPose: nil)
        for t in [76.2, 77, 80, 81.9] {
            m.advance(at: t, contactPose: nil)
            #expect(m.activity == .idle)
        }
        m.advance(at: 82.1, contactPose: nil)
        #expect(m.activity == .turn)
        m.advance(at: 200, contactPose: nil)
        #expect(m.activity == .idle && m.appearance.heading == 0)
    }

    @Test func fullTurnsKeepTheChosenCadenceWhileUndisturbed() {
        for seed in UInt64(0)..<8 {
            var m = DesktopMotion(origin: limits.origin, limits: limits, at: 0, seed: seed)
            var previous = DesktopMotion.Activity.idle
            var lastTurn = 0.0
            var count = 0
            for i in 0...8640 {
                let t = Double(i) / 24
                m.advance(at: t, contactPose: nil)
                if previous != .turn && m.activity == .turn {
                    let interval = t - lastTurn
                    #expect((45.0...75.05).contains(interval))
                    lastTurn = t
                    count += 1
                }
                previous = m.activity
            }
            #expect(count >= 4)
        }
    }

    @Test func anUninterruptedTwoMinuteSeedHasQuietStretchesAndDoesNotRunAPlaylist() {
        var observed = Set<String>()
        var idleCount = 0
        for seed in UInt64(0)..<8 {
            var m = DesktopMotion(origin: limits.origin, limits: limits, at: 0, seed: seed)
            var last = ""
            for i in 0...2880 {
                m.advance(at: Double(i) / 24, contactPose: nil)
                let name = String(describing: m.activity)
                if name == "idle" { idleCount += 1 }
                if name != "idle", last != name { observed.insert(name) }
                last = name
            }
        }
        #expect(observed == ["peek", "swim", "turn"])
        #expect(idleCount > Int(8.0 * 2880 * 0.65))
    }

    @Test
    func onlyAnActiveVisibleContactCanSeedTheTouchPose() {
        var session = PettingSession()
        let generation = session.start()
        let contact = TouchContact(identity: 0, x: 0.5, y: 0.5)
        let visiblePose = PetPose(eyelidClosure: 0.6, breathing: 0.8)
        let outside = session.receive(
            TouchSnapshot(uptime: 1, contact: contact), in: generation, isWithinPettingRegion: false)
        #expect(outside)
        #expect(!session.hasActiveContact)
        session.continueFromVisiblePose(visiblePose)
        #expect(session.frame(at: 1).pose == .rest)

        let inside = session.receive(TouchSnapshot(uptime: 2, contact: contact), in: generation)
        #expect(inside)
        #expect(session.hasActiveContact)
        session.continueFromVisiblePose(visiblePose)
        let handoff = session.frame(at: 2)
        #expect(handoff.gesture == .contact)
        #expect(handoff.pose.eyelidClosure > 0)
        #expect(handoff.pose.breathing > 0)

        let cancelled = session.receive(TouchSnapshot(uptime: 2.1, end: .cancelled), in: generation)
        #expect(cancelled)
        #expect(!session.hasActiveContact)
        let ambiguous = session.receive(TouchSnapshot(uptime: 2.2, contact: contact), in: generation)
        #expect(ambiguous)
        #expect(!session.hasActiveContact)
        #expect(session.frame(at: 3, monitoringContactTimeout: false).pose == .rest)
    }
}

extension DesktopMotionTests {
    @Test func skinHoldKeepsBlinkFinBreathAndDriftAliveInPlace() {
        var m = make(.idle)
        let start=m.appearance.origin
        var poses: [PetPose] = []
        var drifts: [Double] = []
        for i in 0...420 {
            m.advance(at:Double(i)/60,contactPose:nil,skinHeld:true)
            #expect(m.appearance.origin == start && m.activity == .idle)
            poses.append(m.appearance.pose)
            drifts.append(m.appearance.hoverX)
        }
        #expect(poses.contains {$0.eyelidClosure > 0.65})
        #expect((poses.map(\.finDeflection).max()! - poses.map(\.finDeflection).min()!) > 0.20)
        #expect((poses.map(\.breathing).max()! - poses.map(\.breathing).min()!) > 0.50)
        #expect(drifts.max()! - drifts.min()! > 0.02)
    }
    @Test func skinHoldLetsStartedSwimAndDanceFinishWithoutPanelJumpOnRelease() {
        for action: DesktopMotion.Activity in [.swim,.turn] {
            var m=make(action,origin:CGPoint(x:limits.midX,y:limits.midY))
            for i in 0...84 {m.advance(at:Double(i)/60,contactPose:nil)}
            #expect(m.activity == action)
            let start=m.appearance.origin, yaw=m.appearance.displayHeading
            var fins: [Double] = []
            for i in 85...115 {
                m.advance(at:Double(i)/60,contactPose:nil,skinHeld:true)
                #expect(m.appearance.origin == start && m.activity == action)
                let delta = m.appearance.displayHeading-yaw
                #expect(abs(atan2(sin(delta),cos(delta))) < 0.09)
                fins.append(m.appearance.pose.finDeflection)
            }
            #expect(fins.max()! - fins.min()! > 0.10)
            m.advance(at:116.0/60,contactPose:nil)
            #expect(m.activity == action && m.appearance.origin == start)
            for i in 117...480 {
                // Continue the existing action clock; don't queue another journey immediately.
                m.advance(at:Double(i)/60,contactPose:nil,skinHeld:i>300)
                #expect(m.appearance.origin == start)
            }
            #expect(m.activity == .idle)
        }
    }
}
