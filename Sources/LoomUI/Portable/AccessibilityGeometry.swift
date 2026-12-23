import Foundation

enum LoomAccessibilityGeometry {
    static func visibleFrame(
        elementFrame: CGRect,
        relativeRect: CGRect?,
        bounds: CGRect,
        scrollFrames: [CGRect],
        clipped: Bool,
        includesOffscreen: Bool,
        isTrustedApp: Bool
    ) -> CGRect? {
        guard !elementFrame.isEmpty else { return nil }
        let frame = relativeRect?.offsetBy(dx: elementFrame.minX, dy: elementFrame.minY) ?? elementFrame
        guard !frame.isEmpty else { return nil }
        var visible = frame.intersection(bounds)
        for scrollFrame in scrollFrames {
            visible = visible.intersection(scrollFrame)
        }
        guard (includesOffscreen && !clipped && isTrustedApp) || (!visible.isNull && !visible.isEmpty) else { return nil }
        return !clipped && isTrustedApp ? frame : visible
    }

    static func scrollDelta(
        itemMin: CGFloat,
        itemMax: CGFloat,
        viewportMin: CGFloat,
        viewportMax: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> CGFloat? {
        let start = viewportMin + leadingInset
        let end = viewportMax - trailingInset
        if itemMin < start { return itemMin - start }
        if itemMax > end { return min(itemMax - end, itemMin - start) }
        return nil
    }

    static func viewportContains(point: CGPoint, scrollFrames: [CGRect]) -> Bool {
        for frame in scrollFrames {
            if !frame.contains(point) { return false }
        }
        return true
    }

    static func linkRect(rects: [CGRect], origin: CGPoint) -> CGRect {
        rects.reduce(CGRect.null) { $0.union($1) }.offsetBy(dx: origin.x, dy: origin.y)
    }

    static func clampedStep(value: Double, minValue: Double, maxValue: Double, step: Double, up: Bool) -> Double {
        max(minValue, min(maxValue, value + (up ? step : -step)))
    }
}
