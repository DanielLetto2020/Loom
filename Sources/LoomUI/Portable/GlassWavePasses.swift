import Foundation
import LoomCore

extension LoomGlassWaveSpec {
    func color(at index: Int) -> Value {
        index < colors.count ? colors[index] : colors.first ?? .null
    }
}

struct LoomGlassWaveRaster: Equatable {
    let width: Int
    let height: Int
    let maskWidth: Int

    init?(size: CGSize, scale: CGFloat, disc: Bool) {
        guard size.width.isFinite, size.height.isFinite, scale.isFinite,
              size.width > 0, size.height > 0, scale > 0 else { return nil }
        let w = ceil(size.width * scale)
        let h = ceil(size.height * scale)
        let mw = disc ? w : ceil(size.width)
        guard w.isFinite, h.isFinite, mw.isFinite,
              w > 0, h > 0, w <= 8192, h <= 8192, mw < CGFloat(Int.max) else { return nil }
        width = Int(w)
        height = Int(h)
        maskWidth = Int(mw)
    }
}

struct LoomGlassWaveCycle {
    private let slots: [[LoomGlassWaveSlot]]
    private var phase = 0
    private(set) var isFresh = true

    init(_ slots: [[LoomGlassWaveSlot]]) {
        self.slots = slots
    }

    var current: [LoomGlassWaveSlot] { slots[phase] }

    mutating func advance() {
        phase = (phase + 1) % slots.count
        isFresh = false
    }
}

struct LoomGlassWaveMaskLayout: Equatable {
    let bar: CGRect
    let cornerRadius: CGFloat
    let overflow: CGRect
    let stops: [Double]

    init(size: CGSize, spec: LoomGlassWaveSpec) {
        bar = CGRect(x: 0, y: 0, width: size.width, height: spec.rest)
        cornerRadius = min(spec.rest, size.width) / 2
        overflow = CGRect(x: 0, y: spec.rest, width: size.width, height: max(0, size.height - spec.rest))
        let edge = Double(spec.edgeInset(width: size.width))
        stops = [0, edge * 0.5, edge, 1 - edge, 1 - edge * 0.5, 1]
    }
}
