import Foundation
import CoreGraphics

/// The window, its renderer and its touch surface share a single logical size. The model stays in world units.
enum PetDisplayScale: Int, CaseIterable {
    case standard = 100
    case compact = 80
    case small = 60
    case mini = 40

    static let preferenceKey = "PuffPuffDisplayPercent"
    static var preferences: UserDefaults { UserDefaults(suiteName: "local.puffpuff.display") ?? .standard }

    var title: String {
        switch self {
        case .standard: return "Standard (100%)"
        case .compact: return "Compact (80%)"
        case .small: return "Small (60%)"
        case .mini: return "Mini (40%)"
        }
    }
    var windowSize: CGSize {
        let factor = CGFloat(rawValue) / 100
        return CGSize(width: 300 * factor, height: 260 * factor)
    }

    static func saved(in preferences: UserDefaults) -> Self {
        // integer(forKey:) coerces corrupt strings and truncates fractions to otherwise valid sizes.
        guard let value = preferences.object(forKey: preferenceKey) as? NSNumber,
              !["f", "d"].contains(String(cString: value.objCType)),
              let percent = Int(exactly: value.doubleValue) else { return .standard }
        // An earlier release offered a 20% preset. Migrate once to the closest supported size.
        if percent == 20 { Self.mini.save(in: preferences); return .mini }
        return Self(rawValue: percent) ?? .standard
    }

    func save(in preferences: UserDefaults) { preferences.set(rawValue, forKey: Self.preferenceKey) }

    func frame(centeredOn old: CGRect, inside visible: CGRect) -> CGRect {
        let size = windowSize
        func axis(_ center: CGFloat, _ side: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
            min(max(center - side / 2, lo), max(lo, hi - side))
        }
        return CGRect(origin: CGPoint(x: axis(old.midX, size.width, visible.minX, visible.maxX),
                                      y: axis(old.midY, size.height, visible.minY, visible.maxY)), size: size)
    }
}
