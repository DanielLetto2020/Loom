import XCTest
import LoomCore
@testable import LoomUI

final class LinearProgressModelTests: XCTestCase {
    func testOptionsParsesFieldsAndValidRanges() {
        let value: Value = .record([
            "align": .string("center"),
            "round": .bool(true),
            "radius": .double(3.5),
            "minimum": .bool(true),
            "fetching": .double(0.4),
            "preview": .double(0.75),
            "scrubber": .string("dot"),
            "live": .bool(false),
            "scrubUsesControlWidth": .bool(true),
            "ranges": .list([
                .list([.double(0.1), .double(0.3)]),
                .list([.double(0.8), .double(0.2)]),
                .list([.double(0.5)])
            ])
        ])
        let options = LoomLinearOptions(value)
        XCTAssertEqual(options.align, .center)
        XCTAssertTrue(options.round)
        XCTAssertEqual(options.radius, 3.5)
        XCTAssertTrue(options.minimum)
        XCTAssertEqual(options.fetching, 0.4)
        XCTAssertEqual(options.preview, 0.75)
        XCTAssertEqual(options.scrubber, "dot")
        XCTAssertFalse(options.live)
        XCTAssertTrue(options.scrubUsesControlWidth)
        XCTAssertEqual(options.ranges, [0.1..<0.3])
    }

    func testPlaybackParsing() {
        XCTAssertNil(LoomLinearOptions.playback(.record(["offset": .double(1)])))
        let playback = LoomLinearOptions.playback(.record([
            "duration": .double(120),
            "begin": .double(10.5),
            "offset": .double(5),
            "speed": .double(1.5),
            "seek": .double(3.9)
        ]))
        XCTAssertEqual(playback?.duration, 120)
        XCTAssertEqual(playback?.begin, 10.5)
        XCTAssertEqual(playback?.offset, 5)
        XCTAssertEqual(playback?.speed, 1.5)
        XCTAssertEqual(playback?.seek, 3)
    }

    func testContainerFrameAndFractions() {
        let bounds = CGRect(x: 10, y: 0, width: 100, height: 21)
        let insets = Insets(top: 0, leading: 10, bottom: 0, trailing: 20)
        let center = LoomLinearBarGeometry.containerFrame(in: bounds, insets: insets, height: 4, align: .center, scale: 2)
        XCTAssertEqual(center, CGRect(x: 10, y: 8.5, width: 70, height: 4))

        let top = LoomLinearBarGeometry.containerFrame(in: bounds, insets: insets, height: 4, align: .top, scale: 2)
        XCTAssertEqual(top, CGRect(x: 10, y: 0, width: 70, height: 4))

        let bottom = LoomLinearBarGeometry.containerFrame(in: bounds, insets: insets, height: 4, align: .bottom, scale: 2)
        XCTAssertEqual(bottom, CGRect(x: 10, y: 17, width: 70, height: 4))

        XCTAssertEqual(LoomLinearBarGeometry.fraction(atX: 45, container: center), 0.5)
        XCTAssertEqual(LoomLinearBarGeometry.fraction(atX: -5, container: center), 0)
        XCTAssertEqual(LoomLinearBarGeometry.fraction(atX: 200, container: center), 1)
        XCTAssertEqual(LoomLinearBarGeometry.scrubFraction(atX: 60, bounds: bounds, container: center, usesControlWidth: true), 0.5)
        XCTAssertEqual(LoomLinearBarGeometry.scrubFraction(atX: 45, bounds: bounds, container: center, usesControlWidth: false), 0.5)
    }
}
