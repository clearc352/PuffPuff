import Foundation

/// Native click count alone does not prove the first click belonged to this pet.
struct PetDoublePress {
    private struct Tap {let p:CGPoint;let t:Double}
    private var previous:Tap?
    private(set) var anchor:CGPoint?
    private(set) var candidate=false, moved=false
    private var started:Double=0
    mutating func begin(_ p:CGPoint,at t:Double,count:Int,interval:Double) {
        candidate = count >= 2 && previous.map { t >= $0.t && t-$0.t <= interval &&
            hypot(p.x-$0.p.x,p.y-$0.p.y) <= 5 } == true
        anchor=p;started=t;moved=false;previous=nil
    }
    /// Both downs were picked on the displayed mesh. Once the second down owns
    /// the gesture, a blink, fin flick or dent must not revoke it. Window
    /// ownership is still required at the original point until takeover.
    func retainsAnchor(clear: Bool, onSurface: @autoclosure () -> Bool) -> Bool {
        anchor != nil && clear && (candidate || onSurface())
    }

    mutating func track(_ p:CGPoint)->Bool {
        guard let a=anchor else{return false}
        if hypot(p.x-a.x,p.y-a.y)>=5 {moved=true}
        return candidate && moved
    }
    mutating func finish(_ p:CGPoint, eligible:Bool) {
        guard let a=anchor else{return}
        _=track(p)
        if eligible && !moved {previous=Tap(p:a,t:started)}
        anchor=nil;candidate=false;moved=false
    }
    mutating func reset(){self=Self()}
}

/// Align to the native event grid, not the Retina backing grid. AppKit rounds
/// borderless panels down to whole points. A translucent one-point-high panel
/// can have no native receiver at all. Keep the acquired point one row below
/// the top, including fractional and negative screen coordinates.
enum PetGripAperture {
    private static let rim: [(CGFloat, CGFloat)] = [
        (-1, -1), (-1, 1), (1, -1), (1, 1), (0, -1), (0, 1), (-1, 0), (1, 0)
    ]

    static func frame(at p: CGPoint, hits: (CGPoint) -> Bool) -> CGRect? {
        guard p.x.isFinite, p.y.isFinite, hits(p) else { return nil }
        let cell = CGPoint(x: floor(p.x), y: ceil(p.y))
        for r: CGFloat in [6, 3, 1] {
            if rim.allSatisfy({ dx, dy in
                hits(CGPoint(x: cell.x + dx*r, y: cell.y + dy*r))
            }) {
                return CGRect(x: cell.x-r, y: cell.y-r, width: 2*r, height: 2*r)
            }
        }
        // At a silhouette or narrow tail the pointer itself can be the only
        // mesh hit. Keep only its native cell plus the top registration row.
        // Each down is re-picked at the actual event point, never the cell.
        return CGRect(x: cell.x, y: cell.y-1, width: 1, height: 2)
    }
}
