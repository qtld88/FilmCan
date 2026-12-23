import XCTest
@testable import FilmCan

/// Bars of the flow diagram: two cards close together must not share one bar.
final class FlowLinkLayoutTests: XCTestCase {
    private func rects(_ centers: [CGFloat], container: CGFloat) -> [CGRect] {
        let height = FlowLinkView.barHeight(centers: centers, containerHeight: container)
        return centers.map {
            FlowLinkView.barRect(centerY: $0, height: height, width: 8, containerHeight: container, x: 0)
        }
    }

    func test_closeCards_barsStayApart() {
        let bars = rects([43, 123, 213], container: 260)
        for (upper, lower) in zip(bars, bars.dropFirst()) {
            XCTAssertGreaterThanOrEqual(lower.minY - upper.maxY, FlowLinkView.minBarSpacing - 0.01)
        }
    }

    func test_barPushedInsideTheContainer_staysApartFromTheNext() {
        let bars = rects([20, 90], container: 300)
        XCTAssertGreaterThanOrEqual(bars[0].minY, 0)
        XCTAssertGreaterThanOrEqual(bars[1].minY - bars[0].maxY, FlowLinkView.minBarSpacing - 0.01)
    }

    func test_distantOrSingleCards_keepTheFullHeight() {
        XCTAssertEqual(FlowLinkView.barHeight(centers: [80, 280], containerHeight: 400), 86)
        XCTAssertEqual(FlowLinkView.barHeight(centers: [80], containerHeight: 400), 86)
        XCTAssertEqual(FlowLinkView.barHeight(centers: [], containerHeight: 400), 86)
    }
}
