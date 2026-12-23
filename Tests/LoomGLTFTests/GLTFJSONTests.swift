import Foundation
@testable import LoomGLTF
import XCTest

final class GLTFJSONTests: XCTestCase {
    func testBoolIsDistinguishedFromNumbers() throws {
        let data = Data(#"{"flag":true,"off":false,"zero":0,"one":1,"ratio":0.5,"list":[1,2,3]}"#.utf8)
        let root = try J.parse(data, maxDepth: 8)
        XCTAssertEqual(J.bool(root["flag"]), true)
        XCTAssertEqual(J.bool(root["off"]), false)
        XCTAssertNil(J.bool(root["zero"]))
        XCTAssertNil(J.bool(root["one"]))
        XCTAssertNil(J.bool(root["ratio"]))
        XCTAssertNil(J.number(root["flag"]))
        XCTAssertNil(J.number(root["off"]))
        XCTAssertEqual(J.number(root["zero"]), 0)
        XCTAssertEqual(J.number(root["one"]), 1)
        XCTAssertEqual(J.number(root["ratio"]), 0.5)
        XCTAssertEqual(J.index(root["one"]), 1)
        XCTAssertNil(J.index(root["flag"]))
        XCTAssertEqual(J.floats(root["list"], count: 3), [1, 2, 3])
    }
}
