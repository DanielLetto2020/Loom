import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class LayoutHeightIndependenceTests: XCTestCase {
    private final class BaselineMeasurer: TextMeasurer {
        func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize {
            let w = CGFloat(element.style.text.count * 7)
            if maxWidth.isFinite, w > maxWidth, maxWidth > 0 {
                let lines = (w / maxWidth).rounded(.up)
                return CGSize(width: maxWidth, height: 16 * lines)
            }
            return CGSize(width: w, height: 16)
        }

        func imageSize(_ element: Element) -> CGSize {
            CGSize(width: 20, height: 20)
        }

        func firstBaseline(_ element: Element) -> CGFloat? {
            12
        }
    }

    private func collectFrames(_ element: Element) -> [CGRect] {
        var frames = [element.frame]
        for child in element.children {
            frames.append(contentsOf: collectFrames(child))
        }
        return frames
    }

    func testHeightIndependentStacksReuseMeasurementAcrossHeightChange() throws {
        let source = """
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Alpha")
                Image("icon")
                Spacer().frame(height: 8)
            }
            Wrap(spacing: 4) {
                Text("One")
                Text("Two")
                Text("Three")
            }
            Text("Summary line")
        }
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let first = engine.size(rt.root, CGSize(width: 240, height: CGFloat.infinity))
        let countAfterFirst = engine.measureCount
        let second = engine.size(rt.root, CGSize(width: 240, height: 320))
        XCTAssertEqual(engine.measureCount, countAfterFirst)

        let fresh = LoomRuntime(document: doc)
        let freshEngine = LayoutEngine(measurer: FixedMeasurer())
        let expected = freshEngine.size(fresh.root, CGSize(width: 240, height: 320))
        XCTAssertEqual(first, expected)
        XCTAssertEqual(second, expected)
    }

    func testGrowToggleInsideVStackUnderZStackMatchesFreshRuntime() throws {
        let source = """
        state b0 = false
        VStack {
            ZStack {
                VStack {
                    Circle().grow(b0 ? 1 : 0)
                    Text("hello")
                }
            }
        }
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let viewport = CGSize(width: 233.5, height: 400)
        for value in [false, true, false, true] {
            rt.set("b0", .bool(value))
            _ = rt.flush()
            engine.layout(rt.root, in: viewport)

            let fresh = LoomRuntime(document: doc)
            fresh.set("b0", .bool(value))
            _ = fresh.flush()
            let freshEngine = LayoutEngine(measurer: FixedMeasurer())
            freshEngine.layout(fresh.root, in: viewport)
            XCTAssertEqual(collectFrames(rt.root), collectFrames(fresh.root), "b0=\(value)")
        }
    }

    func testFiniteMaxWidthAndMaxHeightReuse() throws {
        let source = """
        VStack(spacing: 4) {
            Text("Some longer text value")
            Rect().frame(height: 18)
        }.frame(maxWidth: 120, maxHeight: 60)
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let first = engine.size(rt.root, CGSize(width: 200, height: 100))
        let countAfterFirst = engine.measureCount
        let second = engine.size(rt.root, CGSize(width: 160, height: 80))
        XCTAssertEqual(engine.measureCount, countAfterFirst)

        let freshMid = LoomRuntime(document: doc)
        let expectedMid = LayoutEngine(measurer: FixedMeasurer()).size(freshMid.root, CGSize(width: 160, height: 80))
        XCTAssertEqual(first, expectedMid)
        XCTAssertEqual(second, expectedMid)

        let third = engine.size(rt.root, CGSize(width: 80, height: 40))
        XCTAssertGreaterThan(engine.measureCount, countAfterFirst)
        let freshSmall = LoomRuntime(document: doc)
        let expectedSmall = LayoutEngine(measurer: FixedMeasurer()).size(freshSmall.root, CGSize(width: 80, height: 40))
        XCTAssertEqual(third, expectedSmall)
    }

    func testLeadingAlignedColumnNaturalPlacementParity() throws {
        let source = """
        VStack(spacing: 4, alignment: .leading) {
            Text("Short")
            Rect().frame(maxWidth: .infinity, height: 12)
            Divider()
            HStack(spacing: 6) {
                Text("A")
                Text("B")
            }
        }
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        for width in [CGFloat(220), 260, 180] {
            let viewport = CGSize(width: width, height: 400)
            engine.layout(rt.root, in: viewport)

            let fresh = LoomRuntime(document: doc)
            LayoutEngine(measurer: FixedMeasurer()).layout(fresh.root, in: viewport)
            XCTAssertEqual(collectFrames(rt.root), collectFrames(fresh.root), "width=\(width)")
        }
    }

    func testNaNProposalDoesNotReuseStaleMeasurement() throws {
        let doc = try LoomCompiler.compile("Text(\"Sample\")")
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let base = CGSize(width: 120, height: 40)
        let measured = engine.size(rt.root, base)

        let nanWidth = CGSize(width: CGFloat.nan, height: 40)
        let nanHeight = CGSize(width: 120, height: CGFloat.nan)
        XCTAssertFalse(LayoutEngine.sameAnswer(rt.root, base, nanWidth))
        XCTAssertFalse(LayoutEngine.sameAnswer(rt.root, base, nanHeight))
        XCTAssertFalse(LayoutEngine.answers(rt.root, base, measured, .exact, nanWidth))
        XCTAssertFalse(LayoutEngine.answers(rt.root, base, measured, .exact, nanHeight))
    }

    func testBaselineColumnReusesHeightIndependentMeasurement() throws {
        let source = """
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Lead")
            VStack(spacing: 2) {
                Text("Top")
                Text("Bottom")
            }
        }
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: BaselineMeasurer())
        for size in [CGSize(width: 240, height: 120), CGSize(width: 200, height: 100), CGSize(width: 280, height: 160)] {
            engine.layout(rt.root, in: size)

            let fresh = LoomRuntime(document: doc)
            LayoutEngine(measurer: BaselineMeasurer()).layout(fresh.root, in: size)
            XCTAssertEqual(collectFrames(rt.root), collectFrames(fresh.root), "size=\(size)")
        }
    }

    func testKeyEntryRemeasuresWhenOfferedHeightChanges() throws {
        let source = """
        HStack {
            KeyEntry()
        }
        """
        let doc = try LoomCompiler.compile(source)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let first = engine.size(rt.root, CGSize(width: 140, height: CGFloat.infinity))
        let second = engine.size(rt.root, CGSize(width: 140, height: 80))

        let fresh = LoomRuntime(document: doc)
        let expected = LayoutEngine(measurer: FixedMeasurer()).size(fresh.root, CGSize(width: 140, height: 80))
        XCTAssertEqual(first.height, 30)
        XCTAssertEqual(second, expected)
        XCTAssertEqual(second.height, 80)
    }

    func testMemoInfiniteWidthHitPreservesWidthRange() throws {
        let doc = try LoomCompiler.compile("""
        VStack(spacing: 4) {
            Text("Title")
            Text("Body text")
        }
        """)
        let rt = LoomRuntime(document: doc)
        let engine = LayoutEngine(measurer: FixedMeasurer())
        let inf = engine.size(rt.root, CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        let infRange = rt.root.widthRange
        _ = engine.size(rt.root, CGSize(width: 220, height: 100))
        let again = engine.size(rt.root, CGSize(width: CGFloat.infinity, height: 100))
        XCTAssertEqual(again, inf)
        XCTAssertEqual(rt.root.widthRange, infRange)
    }
}
