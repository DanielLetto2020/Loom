import XCTest
import LoomGeometry
@testable import LoomUI

final class RowMotionMathTests: XCTestCase {
    func testResizeStartBounds() {
        let old = CGRect(x: 0, y: 100, width: 200, height: 50)
        let new = CGRect(x: 0, y: 140, width: 200, height: 70)

        let layerBounds = CGRect(x: 5, y: 10, width: 190, height: 70)
        XCTAssertEqual(
            LoomRowMotionMath.resizeStartBounds(from: old, to: new, layerBounds: layerBounds, resizes: true, entering: false, isHostedViewLayer: true),
            CGRect(x: 5, y: 10, width: 190, height: 50)
        )
        XCTAssertNil(LoomRowMotionMath.resizeStartBounds(from: old, to: new, layerBounds: layerBounds, resizes: false, entering: false, isHostedViewLayer: true))
        XCTAssertNil(LoomRowMotionMath.resizeStartBounds(from: old, to: new, layerBounds: layerBounds, resizes: true, entering: true, isHostedViewLayer: true))
        XCTAssertNil(LoomRowMotionMath.resizeStartBounds(from: old, to: new, layerBounds: layerBounds, resizes: true, entering: false, isHostedViewLayer: false))
        let tiny = CGRect(x: 0, y: 100, width: 200, height: 50.25)
        XCTAssertNil(LoomRowMotionMath.resizeStartBounds(from: old, to: tiny, layerBounds: layerBounds, resizes: true, entering: false, isHostedViewLayer: true))
    }

    func testDrawnLayerDeltaAllCombinations() {
        let old = CGRect(x: 10, y: 20, width: 100, height: 40)
        let new = CGRect(x: 30, y: 50, width: 120, height: 80)
        let flip: (CGPoint) -> CGPoint = { CGPoint(x: $0.x + 1, y: -$0.y) }

        XCTAssertEqual(LoomRowMotionMath.drawnLayerDelta(from: old, to: new, resizes: false, animatesBounds: false, convert: flip), CGPoint(x: 0, y: 30))
        XCTAssertEqual(LoomRowMotionMath.drawnLayerDelta(from: old, to: new, resizes: false, animatesBounds: true, convert: flip), CGPoint(x: 0, y: 50))
        XCTAssertEqual(LoomRowMotionMath.drawnLayerDelta(from: old, to: new, resizes: true, animatesBounds: false, convert: flip), CGPoint(x: -30, y: 30))
        XCTAssertEqual(LoomRowMotionMath.drawnLayerDelta(from: old, to: new, resizes: true, animatesBounds: true, convert: flip), CGPoint(x: -30, y: 50))
    }

    func testClipGeometryBoundariesAndDirections() {
        let row = CGRect(x: 10, y: 20, width: 100, height: 80)
        XCTAssertNil(LoomRowMotionMath.clipGeometry(row: row, oldHeight: 40, down: 1, tolerance: 0.5, hasForeignMask: true, convert: { $0 }))
        XCTAssertNil(LoomRowMotionMath.clipGeometry(row: row, oldHeight: 80.5, down: 1, tolerance: 0.5, hasForeignMask: false, convert: { $0 }))

        let downward = LoomRowMotionMath.clipGeometry(row: row, oldHeight: 40, down: 1, tolerance: 0.5, hasForeignMask: false, convert: { $0.offsetBy(dx: 5, dy: -5) })
        XCTAssertEqual(downward?.maskFrame, CGRect(x: -85, y: 15, width: 300, height: 80))
        XCTAssertEqual(downward?.startBounds, CGRect(x: 0, y: 0, width: 300, height: 40))
        XCTAssertEqual(downward?.endBounds, CGRect(x: 0, y: 0, width: 300, height: 80))
        XCTAssertEqual(downward?.startPosition, CGPoint(x: 65, y: 35))
        XCTAssertEqual(downward?.endPosition, CGPoint(x: 65, y: 55))

        let upward = LoomRowMotionMath.clipGeometry(row: row, oldHeight: 40, down: -1, tolerance: 0.5, hasForeignMask: false, convert: { $0 })
        XCTAssertEqual(upward?.maskFrame, CGRect(x: -90, y: 20, width: 300, height: 80))
        XCTAssertEqual(upward?.startPosition, CGPoint(x: 60, y: 80))
        XCTAssertEqual(upward?.endPosition, CGPoint(x: 60, y: 60))
    }
}
