import Foundation
import PuffPuffInteraction

/// The three local films and their step-through contact sheets share a 60 Hz
/// clock. Only scripts/GuideArtwork.swift consumes synthetic samples.
enum GuideStoryboard {
    enum Route: Int, CaseIterable {
        case keepRubbing, lift, forehead
        static let menu: [Self] = [.forehead, .keepRubbing, .lift]
        var title: String {
            switch self {
            case .forehead: "摸摸额头"
            case .keepRubbing: "翻肚大笑"
            case .lift: "三纹后抬手"
            }
        }
        var posterResource: String { self == .forehead ? "PuffPuffGuide" : resource }
        var resource: String {
            switch self {
            case .keepRubbing: "PuffPuffGuide-belly"
            case .lift: "PuffPuffGuide-lift"
            case .forehead: "PuffPuffGuide-head"
            }
        }
        // Time spent moving ≠ wall time; the offline recognizers check that
        // these releases actually produce the indicated result.
        var releaseFrame: Int {
            switch self {
            case .keepRubbing: 223
            case .lift: 151
            case .forehead: 342
            }
        }
        var count: Int {
            switch self {
            case .keepRubbing: 470
            case .lift: 244
            case .forehead: 444
            }
        }
        var keyframes: [Int] {
            switch self {
            case .keepRubbing: [0, 45, 105, 166, 217, 287, 372, count-1]
            case .lift: [0, 45, 102, 136, 150, 164, 190, count-1]
            case .forehead: [0, 27, 88, 200, 332, 372, 401, count-1]
            }
        }
        var release: Double { Double(releaseFrame) / fps }
    }
    static let fps = 60.0
    static let columns = 4, rows = 2, tileWidth = 720, tileHeight = 432
    static func duration(_ route: Route) -> Double { Double(route.count)/fps }
    static func stops(_ route: Route) -> [Double] {
        route.keyframes.dropLast().map { Double($0)/fps } + [duration(route)]
    }
    static func poster(_ t: Double, route: Route) -> Int {
        let keys = stops(route)
        return keys.lastIndex { t >= $0 } ?? 0
    }
}
