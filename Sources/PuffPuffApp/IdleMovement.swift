import Foundation
import PuffPuffInteraction

/// Per-instance streams make the policy reproducible without per-frame allocations or global random state.
struct MotionRandom {
    var seed: UInt64

    mutating func unit() -> Double {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992.0
    }

    mutating func pick(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + unit() * (range.upperBound - range.lowerBound)
    }
}

struct IdleRhythms {
    private struct Channel {
        let gap: ClosedRange<Double>
        let duration: ClosedRange<Double>
        var random: MotionRandom
        var start: Double
        var span: Double
        var next: Double

        init(_ gap: ClosedRange<Double>, _ duration: ClosedRange<Double>, at time: Double, seed: UInt64) {
            self.gap = gap
            self.duration = duration
            var random = MotionRandom(seed: seed)
            start = time - duration.upperBound
            span = duration.lowerBound
            next = time + random.pick(gap)
            self.random = random
        }

        mutating func sample(at time: Double) -> Double {
            if time >= next {
                start = time
                span = random.pick(duration)
                next = time + span + random.pick(gap)
            }
            let p = (time - start) / span
            guard p >= 0 && p < 1 else { return 0 }
            let halfWave = sin(.pi * p)
            return halfWave * halfWave
        }
    }

    private var blink: Channel
    private var fins: Channel
    private let breathOffset: Double

    init(at time: Double, seed: UInt64) {
        blink = Channel(3.8...8.6, 0.19...0.28, at: time, seed: seed)
        fins = Channel(1.0...3.7, 0.65...1.25, at: time, seed: seed ^ 0xD6E8_FEB8_6659_FD93)
        var random = MotionRandom(seed: seed ^ 0x94D0_49BB)
        breathOffset = random.pick(0...(2 * .pi))
    }

    mutating func sample(at time: Double, elapsed: Double) -> PetPose {
        // Modulating phase (not elapsed / a changing period) keeps breathing continuous during contact, even on re-touch.
        let phase =
            2 * .pi * elapsed / 4.45 + 0.61 * (sin(elapsed * 0.29 + breathOffset) - sin(breathOffset))
        return PetPose(
            finDeflection: 0.24 * fins.sample(at: time) * sin(elapsed * 9.8),
            eyelidClosure: 0.96 * blink.sample(at: time), breathing: (1 - cos(phase)) * 0.5)
    }
}

/// Reflect an unfolded path at the usable rectangle's edges. Rounding is spatial, not frame-rate
/// dependent: near a wall the normal speed tapers to zero, then reverses, while tangential travel
/// continues. No velocity integration, screen hopping, iterative collisions or edge-event timers.
struct SwimPath {
    struct Axis {
        let lo, length, radius, unfoldedStart, travel, bend: Double
        private static func soften(_ v: Double, _ r: Double) -> Double {
            if v >= r { return v }
            let u = v / r
            return r * u * u * (2-u)
        }
        private static func unsoften(_ v: Double, _ r: Double) -> Double {
            if v <= 0 || v >= r { return v }
            var a=0.0, b=r
            for _ in 0..<36 {
                let m=(a+b)/2
                if soften(m,r)<v { a=m } else { b=m }
            }
            return (a+b)/2
        }
        init(lo: Double, hi: Double, start: Double, travel proposed: Double, bend: Double) {
            self.lo=lo; length=max(0,hi-lo)
            radius=min(17,length*0.25)
            let home=min(length,max(0,start-lo))
            unfoldedStart = home <= length/2 ? Self.unsoften(home,radius) :
                length - Self.unsoften(length-home,radius)
            var dx = max(-0.82*length,min(0.82*length,proposed))
            // At the wall already: swim inward from the first stroke, never stick or flutter.
            if (home < 1.5 && dx < 0) || (length-home < 1.5 && dx > 0) { dx = -dx }
            travel = length < 18 ? 0 : dx
            let room = min(length*0.16,max(17,abs(dx)*0.24))
            self.bend = length < 18 ? 0 : max(-room,min(room,bend))
        }
        func position(_ u: Double) -> Double {
            guard length > 0 else { return lo }
            let raw = unfoldedStart + travel*u + bend*sin(.pi*u)
            var m=raw.truncatingRemainder(dividingBy:2*length)
            if m<0 {m+=2*length}
            let folded=min(m,2*length-m)
            return lo+(folded<=length/2 ? Self.soften(folded,radius) :
                        length-Self.soften(length-folded,radius))
        }
    }

    enum Rail: CaseIterable { case left, right, bottom, top
        var vertical: Bool { self == .left || self == .right }
        var low: Bool { self == .left || self == .bottom }
        func distance(_ p: CGPoint, _ r: CGRect) -> Double {
            switch self {
            case .left: p.x-r.minX
            case .right: r.maxX-p.x
            case .bottom: p.y-r.minY
            case .top: r.maxY-p.y
            }
        }
    }
    let start: CGPoint
    let rail: Rail
    let tangent: Axis
    let wall, startDepth, rebound, ripple, contact, length: Double
    let direction: Double
    let durationFactor: Double

    // The normal coordinate actually reaches the chosen boundary. Tangent motion continues
    // through contact; the normal component slows to zero, reverses, and parks near the rail.
    func point(_ raw: Double) -> CGPoint {
        let u=DesktopMotion.unit(raw)
        if u == 0 { return start }
        let depth: Double
        if u < contact {
            let t=u/contact
            // A little outward scallop is perceptible even when starting ON this edge.
            depth=startDepth*(1-t)*(1-t)+ripple*pow(sin(.pi*t),2)
        } else {
            depth=rebound*DesktopMotion.ease((u-contact)/(1-contact))
        }
        let n=wall+(rail.low ? depth : -depth), along=tangent.position(u)
        return rail.vertical ? CGPoint(x:n,y:along) : CGPoint(x:along,y:n)
    }

    func reversingTangent() -> Self {
        let reverse = Axis(lo: tangent.lo, hi: tangent.lo + tangent.length,
                           start: rail.vertical ? start.y : start.x,
                           travel: -tangent.travel, bend: -tangent.bend)
        return Self(start: start, rail: rail, tangent: reverse, wall: wall, startDepth: startDepth,
                    rebound: rebound, ripple: ripple, contact: contact, length: length,
                    direction: -direction, durationFactor: durationFactor)
    }

    func course(_ u: Double) -> CGPoint {
        let p=point(max(0,u-0.022)),q=point(min(1,u+0.022))
        // Near a corner, keep a finite turn radius rather than snapping heading at zero velocity.
        let div=max(3.5,hypot(q.x-p.x,q.y-p.y))
        return CGPoint(x:(q.x-p.x)/div,y:(q.y-p.y)/div)
    }

    static func make(from start: CGPoint, limits r: CGRect, carrying prior: (Rail,Double)?,
                     random: inout MotionRandom) -> Self? {
        // A panel larger than a screen leaves a degenerate axis. Follow the one remaining
        // movable axis; when neither offers room there is no trip and no collision to fake.
        let candidates=Rail.allCases.filter { ($0.vertical ? r.height:r.width) >= 30 }
        guard var rail=candidates.min(by:{$0.distance(start,r)<$1.distance(start,r)}) else {return nil}
        if let p=prior, candidates.contains(p.0),
           p.0.distance(start,r) <= rail.distance(start,r)+5 {rail=p.0}
        let normalSpan=rail.vertical ? r.width:r.height, depth=rail.distance(start,r)
        let lo=rail.vertical ? r.minY:r.minX, hi=rail.vertical ? r.maxY:r.maxX
        let along=rail.vertical ? start.y:start.x, span=hi-lo
        let normalLo=rail.vertical ? r.minX:r.minY
        let wall=rail.low ? normalLo : normalLo+normalSpan
        let lane=min(span*0.55,random.pick(108...148))
        var direction=(prior?.0 == rail ? prior?.1 : nil) ?? (random.unit()<0.5 ? -1.0:1.0)
        if (direction < 0 && along-lo < lane*0.50) || (direction > 0 && hi-along < lane*0.50) {
            direction = -direction
        }
        let tangent=Axis(lo:lo,hi:hi,start:along,travel:direction*lane,bend:0)
        let rebound=min(normalSpan*0.30,random.pick(19...30))
        let ripple=min(normalSpan*0.16, max(0,12-depth*0.28))
        let length=hypot(depth,lane)+rebound
        return Self(start:start,rail:rail,tangent:tangent,wall:wall,startDepth:depth,rebound:rebound,
                    ripple:ripple,contact:random.pick(0.58...0.70),length:length,direction:direction,
                    durationFactor:min(2.65,max(1,(depth+36)/177)))
    }

}

/// Short screen-local arc with a pair of fin pushes. The vertical and horizontal excursions vanish
/// smoothly at both ends. Its return is guaranteed inside the SAME per-screen rectangle as swim.
struct IdleDance {
    let anchor: CGPoint
    let side, lift, spin: Double
    init(from point: CGPoint, limits: CGRect, direction: Double) {
        anchor=point; spin=direction
        let left=point.x-limits.minX,right=limits.maxX-point.x
        let pickLeft = direction<0 ? left>=min(18,right) : right<min(18,left)
        side=pickLeft ? -min(42,left):min(42,right)
        let up=limits.maxY-point.y, down=point.y-limits.minY
        lift=up >= min(12,down) ? min(32,up) : -min(32,down)
    }
    func sample(_ p:Double)->(point:CGPoint,heading:Double,pose:PetPose) {
        func ramp(_ a:Double,_ b:Double)->Double {DesktopMotion.ease(DesktopMotion.unit((p-a)/(b-a)))}
        func beat(_ a:Double,_ b:Double,_ end:Double)->Double {
            return ramp(a,b)*(1-ramp(b,end))
        }
        let prepare=beat(0,0.14,0.27), main=ramp(0.14,0.63), finish=ramp(0.54,0.91)
        let pivot=beat(0.13,0.47,0.96), liftBeat=beat(0.08,0.31,0.6)+0.58*beat(0.56,0.75,0.96)
        let heading=spin*(2 * .pi*(0.72*main+0.28*finish)-0.22*prepare)
        let open=beat(0.12,0.26,0.45), tuck=beat(0.32,0.46,0.61), float=beat(0.56,0.71,0.88)
        let pose=PetPose(lean:spin*(-0.57*prepare+0.86*open-0.58*float),
                         gaze:spin*(-0.25*prepare+0.25*pivot),
                         finDeflection:0.96*open-0.73*tuck+0.88*float,
                         eyelidClosure:0.26*beat(0.73,0.84,0.95), attention:0.22*open)
        return (CGPoint(x:anchor.x+side*pivot,y:anchor.y+lift*liftBeat),heading,pose)
    }
}
