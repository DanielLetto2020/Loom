import Foundation
@testable import LoomUI
import XCTest

final class AccessibilityGeometryTests: XCTestCase {
    func testVisibleFrameClipsAndAllowsTrustedOffscreenFrames() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let elementFrame = CGRect(x: 20, y: 120, width: 80, height: 30)

        XCTAssertNil(LoomAccessibilityGeometry.visibleFrame(elementFrame: .zero, relativeRect: nil, bounds: bounds, scrollFrames: [], clipped: true, includesOffscreen: true, isTrustedApp: true))
        XCTAssertNil(LoomAccessibilityGeometry.visibleFrame(elementFrame: CGRect(x: 10, y: 10, width: 100, height: 60), relativeRect: .zero, bounds: bounds, scrollFrames: [], clipped: false, includesOffscreen: true, isTrustedApp: true))
        XCTAssertNil(LoomAccessibilityGeometry.visibleFrame(elementFrame: elementFrame, relativeRect: nil, bounds: bounds, scrollFrames: [], clipped: true, includesOffscreen: false, isTrustedApp: true))
        XCTAssertNil(LoomAccessibilityGeometry.visibleFrame(elementFrame: elementFrame, relativeRect: nil, bounds: bounds, scrollFrames: [], clipped: false, includesOffscreen: true, isTrustedApp: false))
        XCTAssertEqual(
            LoomAccessibilityGeometry.visibleFrame(elementFrame: elementFrame, relativeRect: nil, bounds: bounds, scrollFrames: [], clipped: false, includesOffscreen: true, isTrustedApp: true),
            elementFrame
        )

        let inside = CGRect(x: 10, y: 10, width: 100, height: 60)
        let clip = CGRect(x: 50, y: 20, width: 100, height: 30)
        XCTAssertEqual(
            LoomAccessibilityGeometry.visibleFrame(elementFrame: inside, relativeRect: CGRect(x: 10, y: 0, width: 90, height: 60), bounds: bounds, scrollFrames: [clip], clipped: true, includesOffscreen: false, isTrustedApp: true),
            CGRect(x: 50, y: 20, width: 60, height: 30)
        )
    }

    func testScrollDeltaRespectsInsetsAndTallItems() {
        XCTAssertEqual(
            LoomAccessibilityGeometry.scrollDelta(itemMin: 5, itemMax: 120, viewportMin: 0, viewportMax: 100, leadingInset: 10, trailingInset: 10),
            -5
        )
        XCTAssertEqual(
            LoomAccessibilityGeometry.scrollDelta(itemMin: 50, itemMax: 120, viewportMin: 0, viewportMax: 100, leadingInset: 10, trailingInset: 10),
            30
        )
        XCTAssertEqual(
            LoomAccessibilityGeometry.scrollDelta(itemMin: 20, itemMax: 140, viewportMin: 0, viewportMax: 100, leadingInset: 10, trailingInset: 10),
            10
        )
        XCTAssertNil(
            LoomAccessibilityGeometry.scrollDelta(itemMin: 20, itemMax: 60, viewportMin: 0, viewportMax: 100, leadingInset: 10, trailingInset: 10)
        )
    }

    func testViewportContainsLinkRectAndClampedStep() {
        let frames = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 20, y: 20, width: 60, height: 60)]
        XCTAssertTrue(LoomAccessibilityGeometry.viewportContains(point: CGPoint(x: 40, y: 40), scrollFrames: frames))
        XCTAssertFalse(LoomAccessibilityGeometry.viewportContains(point: CGPoint(x: 10, y: 40), scrollFrames: frames))

        let union = LoomAccessibilityGeometry.linkRect(rects: [CGRect(x: 2, y: 3, width: 10, height: 5), CGRect(x: 12, y: 1, width: 8, height: 10)], origin: CGPoint(x: 100, y: 200))
        XCTAssertEqual(union, CGRect(x: 102, y: 201, width: 18, height: 10))
        XCTAssertTrue(LoomAccessibilityGeometry.linkRect(rects: [], origin: .zero).isNull)

        XCTAssertEqual(LoomAccessibilityGeometry.clampedStep(value: 0.9, minValue: 0, maxValue: 1, step: 0.25, up: true), 1)
        XCTAssertEqual(LoomAccessibilityGeometry.clampedStep(value: 0.1, minValue: 0, maxValue: 1, step: 0.25, up: false), 0)
        XCTAssertEqual(LoomAccessibilityGeometry.clampedStep(value: 0.5, minValue: 0, maxValue: 1, step: 0.25, up: true), 0.75)
    }
}
