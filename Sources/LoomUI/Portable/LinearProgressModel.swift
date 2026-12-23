import Foundation
import LoomCore

struct LoomLinearOptions: Equatable {
    enum Align { case bottom, center, top }

    var align: Align = .bottom
    var round = false
    var radius: CGFloat?
    var minimum = false
    var fetching: CGFloat = 0
    var fetchingColor: Value = .null
    var ranges: [Range<CGFloat>] = []
    var preview: CGFloat?
    var previewColor: Value = .null
    var scrubber = ""
    var live = true
    var scrubUsesControlWidth = false

    struct Playback: Equatable {
        var duration: Double
        var begin: Double?
        var offset: Double
        var speed: Float
        var seek: Int?
    }

    init(_ v: Value) {
        guard case let .record(r) = v else { return }
        for (k, value) in r {
            switch k {
            case "align":
                switch value.text {
                case "center": align = .center
                case "top": align = .top
                default: align = .bottom
                }
            case "round": round = value.isTruthy
            case "radius": radius = value.asDouble.map { CGFloat($0) }
            case "minimum": minimum = value.isTruthy
            case "fetching": fetching = value.asDouble.map { CGFloat($0) } ?? 0
            case "fetchingColor": fetchingColor = value
            case "preview": preview = value.asDouble.map { CGFloat($0) }
            case "previewColor": previewColor = value
            case "scrubber": scrubber = value.text
            case "live": live = value.isTruthy
            case "scrubUsesControlWidth": scrubUsesControlWidth = value.isTruthy
            case "ranges":
                ranges = (value.asList ?? []).compactMap { item in
                    guard let pair = item.asList, pair.count == 2, let a = pair[0].asDouble, let b = pair[1].asDouble, a <= b else { return nil }
                    return CGFloat(a)..<CGFloat(b)
                }
            default: break
            }
        }
    }

    private static let durationField = LoomFieldSite.make("duration")
    private static let beginField = LoomFieldSite.make("begin")
    private static let offsetField = LoomFieldSite.make("offset")
    private static let speedField = LoomFieldSite.make("speed")
    private static let seekField = LoomFieldSite.make("seek")

    static func playback(_ v: Value) -> Playback? {
        guard case let .record(p) = v, let duration = durationField.read(p).asDouble else { return nil }
        return Playback(
            duration: duration,
            begin: beginField.read(p).asDouble,
            offset: offsetField.read(p).asDouble ?? 0,
            speed: Float(speedField.read(p).asDouble ?? 1),
            seek: seekField.read(p).asDouble.flatMap { Int(exactly: $0.rounded(.towardZero)) }
        )
    }
}

enum LoomLinearBarGeometry {
    static func floorToScale(_ v: CGFloat, _ scale: CGFloat) -> CGFloat {
        let s = max(1, scale)
        return (v * s).rounded(.down) / s
    }

    static func containerFrame(in bounds: CGRect, insets: Insets, height: CGFloat, align: LoomLinearOptions.Align, scale: CGFloat) -> CGRect {
        let w = bounds.width - insets.leading - insets.trailing
        switch align {
        case .bottom: return CGRect(x: insets.leading, y: bounds.height - height, width: w, height: height)
        case .top: return CGRect(x: insets.leading, y: 0, width: w, height: height)
        case .center: return CGRect(x: insets.leading, y: floorToScale((bounds.height - height) / 2, scale), width: w, height: height)
        }
    }

    static func fraction(atX x: CGFloat, container: CGRect) -> CGFloat {
        guard container.width > 0 else { return 0 }
        return min(max(max(x - container.minX, 0) / container.width, 0), 1)
    }

    static func scrubFraction(atX x: CGFloat, bounds: CGRect, container: CGRect, usesControlWidth: Bool) -> Double {
        guard usesControlWidth else { return Double(Float(fraction(atX: x, container: container))) }
        guard bounds.width > 0 else { return 0 }
        return Double(min(max((x - bounds.minX) / bounds.width, 0), 1))
    }
}
