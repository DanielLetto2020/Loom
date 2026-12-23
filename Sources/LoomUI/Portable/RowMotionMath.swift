import Foundation
import LoomCore
import LoomGeometry

public enum LoomRowMotionMath {
    public static let positionTolerance: CGFloat = 0.25

    public struct ClipGeometry: Equatable {
        public let maskFrame: CGRect
        public let startBounds: CGRect
        public let endBounds: CGRect
        public let startPosition: CGPoint
        public let endPosition: CGPoint

        public init(maskFrame: CGRect, startBounds: CGRect, endBounds: CGRect, startPosition: CGPoint, endPosition: CGPoint) {
            self.maskFrame = maskFrame
            self.startBounds = startBounds
            self.endBounds = endBounds
            self.startPosition = startPosition
            self.endPosition = endPosition
        }
    }

    public static func resizeStartBounds(from old: CGRect, to new: CGRect, layerBounds: CGRect, resizes: Bool, entering: Bool, isHostedViewLayer: Bool) -> CGRect? {
        guard resizes, !entering, isHostedViewLayer, abs(old.height - new.height) > positionTolerance else { return nil }
        return CGRect(x: layerBounds.minX, y: layerBounds.minY, width: layerBounds.width, height: old.height)
    }

    public static func drawnLayerDelta(from old: CGRect, to new: CGRect, resizes: Bool, animatesBounds: Bool, convert: (CGPoint) -> CGPoint) -> CGPoint {
        let from = convert(CGPoint(x: old.midX, y: animatesBounds ? old.midY : old.minY))
        let to = convert(CGPoint(x: new.midX, y: animatesBounds ? new.midY : new.minY))
        return CGPoint(x: resizes ? from.x - to.x : 0, y: from.y - to.y)
    }

    public static func clipGeometry(row: CGRect, oldHeight: CGFloat, down: CGFloat, tolerance: CGFloat, hasForeignMask: Bool, convert: (CGRect) -> CGRect) -> ClipGeometry? {
        guard !hasForeignMask, abs(oldHeight - row.height) > tolerance else { return nil }
        let start = convert(LoomRowCapture.clipRegion(of: row, height: oldHeight, down: down))
        let end = convert(LoomRowCapture.clipRegion(of: row, height: row.height, down: down))
        return ClipGeometry(
            maskFrame: end,
            startBounds: CGRect(origin: .zero, size: start.size),
            endBounds: CGRect(origin: .zero, size: end.size),
            startPosition: CGPoint(x: start.midX, y: start.midY),
            endPosition: CGPoint(x: end.midX, y: end.midY)
        )
    }
}
