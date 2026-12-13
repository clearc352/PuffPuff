import Foundation
import simd
import PuffPuffInteraction

enum PetSurfaceHit: Equatable {
    case eye(PetEyeSide), bridge(Double, BrowCarry), crown(Double), pettingRim(Double), continuationBrow(Double), extendedBrow(Double), upperForehead(Double), foreheadMargin, gripOnly(Double), belly(Double), fin(PectoralSide), snout, other, empty

    // The broader tactile zone must NEVER arm a click window or become a drag handle.
    var dragHead: Double? {
        switch self { case .bridge(let n,_), .crown(let n), .gripOnly(let n): n; default: nil }
    }
    var pettingHead: Double? {
        switch self { case .bridge(let n,.strict), .crown(let n), .pettingRim(let n): n; default: nil }
    }
    var belly: Double? { if case .belly(let n) = self { return n }; return nil }
    var eye:PetEyeSide? { if case .eye(let side)=self{return side};return nil }
    var fin: PectoralSide? { if case .fin(let side)=self{return side};return nil }
    var acceptsPointer: Bool { dragHead != nil || belly != nil || eye != nil || fin != nil }

    /// Authored +X is the front. Only classify the closest Body triangle (never a screen rectangle).
    static func body(_ p: SIMD3<Float>, canSeeFront: Bool = true, gaze:Float=0, closure:Float=0, look:SIMD2<Float> = .zero, eyeEligible:Bool=true) -> Self {
        let old=originalBody(p,canSeeFront:canSeeFront)
        guard old.dragHead==nil else{return old}
        // Nearest Body surface and strictly authored ocular patch already reject the
        // opposite eye; a real lateral eye remains visible after the nose turns away.
        if eyeEligible,let eye=PetEyePatch.side(at:p,gaze:gaze,closure:closure,look:look) {return .eye(eye)}
        guard canSeeFront else{return old}
        let z=p.z-0.004, side=abs(z)
        let bridge = p.x>0.34 && side<0.077 && p.y>0.039+0.16*side && p.y<0.145
        // Complete the visible arch across the upper bridge, over both eyes,
        // and onto the near temple. This is only an addition to raw rubSurface:
        // keep the existing bridge handle and never open a new click aperture.
        if old == .other, p.y > 0.060, p.y < 0.18, side < 0.389,
           p.x > 0.165 || (p.x > 0.008 && side > 0.30),
           !PetEyePatch.protectsBrow(p,gaze:gaze,look:look) {
            let n=Double(max(-1,min(1,-z/0.22)))
            return bridge ? .bridge(n,.far) : .upperForehead(n)
        }
        guard bridge else {
            guard old == .other else {return old}
            return upperForeheadSurface(p, side:side, signedZ:z)
        }
        switch old {
        case .pettingRim(let n):return .bridge(n,.strict)
        case .continuationBrow(let n):return .bridge(n,.near)
        case .extendedBrow(let n):return .bridge(n,.far)
        case .other:return .bridge(Double(max(-1,min(1,-z/0.22))),.blank)
        default:return old
        }
    }
    // Only a nearest, front-visible Body triangle reaches here, after the old
    // brow, eye and bridge were classified. The wide cap is real visible skin,
    // not a screen box. Keep the rear hemisphere, eye line, nose and fins out.
    private static func upperForeheadSurface(_ p:SIMD3<Float>, side:Float, signedZ:Float)->Self {
        guard p.y < 0.462, side < 0.398 else {return .other}
        // The authored eye can reach y=0.102 in its highest gaze; leave a
        // guard above that envelope even when blinking disables eye acquisition.
        let browFloor:Float = 0.111 + 0.09*max(0,side-0.27)
        let frontTemple = side < 0.389 && ((p.x > 0.165 && p.y > browFloor) ||
            (p.x > 0.008 && p.y > 0.145 + 0.075*side))
        let top = p.x > -0.167 && side < 0.368 && p.y > 0.307 + 0.11*side
        if frontTemple || top {
            return .upperForehead(Double(max(-1,min(1,-signedZ/0.22))))
        }
        // Non-scoring seam beside the temples and immediately behind the crown:
        // may pause an established finger, never starts a rub or changes a click.
        if (p.x > 0.165 && p.y > 0.104 + 0.055*max(0,side-0.27)) ||
            (p.x > 0.03 && p.y > 0.134 + 0.058*side) ||
            (p.x > -0.195 && p.y > 0.303 + 0.095*side) {
            return .foreheadMargin
        }
        return .other
    }

    static func originalBody(_ p: SIMD3<Float>, canSeeFront: Bool) -> Self {
        let z = p.z - 0.004
        let side = abs(z)
        // Bit-for-bit the previous grip boundary, including its response inside the core.
        if p.x > 0.045, p.y > 0.105 + 0.28 * side, p.y < 0.443,
           side < 0.22, p.x + 1.72 * p.y > 0.535,
           !(side > 0.115 && p.y < 0.166) {
            let x = Double(max(-1, min(1, -z / 0.22)))
            return canSeeFront ? .crown(x) : .gripOnly(x)
        }
        // Small continuous extensions on the front crown, temples high above the eyes
        // and the bridge between them; never the painted eye band, side fins or occiput.
        // Strict acquisition and native grip stay bit-for-bit unchanged. Only an already
        // physically rubbing finger can use a small safe band on the visible upper brow.
        func continuation() -> Self {
            guard canSeeFront, p.x > 0.007, p.y < 0.454, side < 0.306,
                  p.y > (side > 0.102 ? 0.163 + 0.07*side : 0.091),
                  p.x + 1.72*p.y > 0.460 else {
                // Only the superior front/bridge reaches this outer band. Stay above
                // the lateral painted eyes, and never classify fins or the rear crown.
                guard canSeeFront, p.x > 0.008, p.y < 0.460, side < 0.355,
                      p.y > (side > 0.096 ? 0.151 + 0.10*side : 0.089),
                      p.x + 1.72*p.y > 0.405 else {
                    // Visible top of the crown just behind the old frontal meridian.
                    // Never include the occiput, a painted eye or a hidden face.
                    if canSeeFront, p.x > -0.045, side < 0.305,
                       p.y > 0.305 + 0.12*side, p.y < 0.46 {
                        return .continuationBrow(Double(max(-1,min(1,-z/0.22))))
                    }
                    return .other
                }
                return .extendedBrow(Double(max(-1,min(1,-z/0.22))))
            }
            return .continuationBrow(Double(max(-1,min(1,-z/0.22))))
        }
        guard canSeeFront, p.x > 0.036, p.y > 0.085 + 0.26 * side, p.y < 0.450,
              side < 0.247, p.x + 1.72 * p.y > 0.500,
              !(side > 0.112 && p.y < 0.154) else { return continuation() }
        return .pettingRim(Double(max(-1, min(1, -z / 0.22))))
    }
}

/// A press records a global AppKit point and the panel origin exactly once. Never integrate local
/// mouse deltas after the panel has moved. All dimensions here are logical points, not backing pixels.
struct HeadGrab {
    let down: CGPoint
    let start: CGPoint
    private(set) var moving = false
    mutating func position(for pointer: CGPoint) -> CGPoint? {
        let dx = pointer.x - down.x, dy = pointer.y - down.y
        if hypot(dx, dy) >= 5 { moving = true }
        return moving ? CGPoint(x: start.x + dx, y: start.y + dy) : nil
    }
}

struct PetDragScreen {
    let frame: CGRect
    let usable: CGRect

    static func place(_ origin: CGPoint, size: CGSize, pointer: CGPoint, screens: [Self], final: Bool) -> CGPoint {
        guard !screens.isEmpty else { return origin }
        let rect = CGRect(origin: origin, size: size)
        // Only slide across a seam if every part of the panel is on someone's *usable* desktop.
        if !final && covered(rect, by: screens.map(\.usable)) { return origin }
        let target = screens.first { $0.frame.contains(pointer) } ??
            screens.max { area(rect.intersection($0.usable)) < area(rect.intersection($1.usable)) }!
        return CGPoint(x: min(max(origin.x,target.usable.minX),max(target.usable.minX,target.usable.maxX-size.width)),
                       y: min(max(origin.y,target.usable.minY),max(target.usable.minY,target.usable.maxY-size.height)))
    }
    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width*r.height }
    private static func covered(_ r: CGRect, by screens: [CGRect]) -> Bool {
        var pending = [r]
        for s in screens {
            var next: [CGRect] = []
            for p in pending {
                let i = p.intersection(s)
                guard !i.isNull,i.width>0,i.height>0 else { next.append(p);continue }
                for q in [CGRect(x:p.minX,y:p.minY,width:i.minX-p.minX,height:p.height),
                          CGRect(x:i.maxX,y:p.minY,width:p.maxX-i.maxX,height:p.height),
                          CGRect(x:i.minX,y:p.minY,width:i.width,height:i.minY-p.minY),
                          CGRect(x:i.minX,y:i.maxY,width:i.width,height:p.maxY-i.maxY)] where q.width>0 && q.height>0 { next.append(q) }
            }
            pending = next
        }
        return pending.isEmpty
    }
}


