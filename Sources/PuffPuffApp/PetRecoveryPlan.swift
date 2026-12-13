import AppKit

/// Geometry is only used to select a destination, never to grant the input. The
/// real displayed crown is re-hit-tested through the ordinary route after moving.
enum PetRecoveryPlan {
    static func origin(from current:CGPoint, limits:CGRect, crown:[CGPoint], above:[CGRect])->CGPoint? {
        guard !crown.isEmpty,!limits.isNull else{return nil}
        let dx=28.0,dy=28.0
        var xs=[current.x,limits.minX,limits.maxX], ys=[current.y,limits.minY,limits.maxY]
        for n in 0...Int(ceil(limits.width/dx)) {xs.append(min(limits.maxX,limits.minX+CGFloat(n)*dx))}
        for n in 0...Int(ceil(limits.height/dy)) {ys.append(min(limits.maxY,limits.minY+CGFloat(n)*dy))}
        var best:CGPoint?,cost=Double.infinity
        for x in xs {for y in ys {
            let delta=hypot(x-current.x,y-current.y)
            guard delta>=6,delta<cost else{continue}
            guard crown.allSatisfy({ q in
                let p=CGPoint(x:x+q.x,y:y+q.y)
                return !above.contains{ $0.insetBy(dx:-12,dy:-12).contains(p) }
            }) else{continue}
            cost=delta;best=CGPoint(x:x,y:y)
        }}
        return best
    }
}

/// Real, posed patches in panel-local points. Used only for trip planning and
/// an explicit recovery request; NEVER substitutes for the live ownership gate.
struct PettingFootprint {
    let head: [CGPoint]
    let belly: [CGPoint]

    init?(head: [CGPoint], belly: [CGPoint]) {
        guard !head.isEmpty, !belly.isEmpty else { return nil }
        self.head = head
        self.belly = belly
    }

    /// A visible edge of the transparent canvas is not a usable touch target.
    /// Conversely a small intersection alone must not veto an autonomous swim.
    func sealed(at origin: CGPoint, by obstacles: [CGRect]) -> Bool {
        func covered(_ p: CGPoint) -> Bool {
            let q = CGPoint(x: origin.x+p.x, y: origin.y+p.y)
            return obstacles.contains { $0.contains(q) }
        }
        return head.allSatisfy(covered) && belly.allSatisfy(covered)
    }

    /// Use a real sample near each centroid, not the centroid itself: a curved
    /// brow or the gap between two islands may have no hit at the mean.
    static func core(_ points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        let x = points.reduce(0) { $0+$1.x } / CGFloat(points.count)
        let y = points.reduce(0) { $0+$1.y } / CGFloat(points.count)
        return points.min { hypot($0.x-x,$0.y-y) < hypot($1.x-x,$1.y-y) }
    }
}
