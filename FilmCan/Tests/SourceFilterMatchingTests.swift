import XCTest
@testable import FilmCan

final class SourceFilterMatchingTests: XCTestCase {

    func test_normalizedPatterns_trimsAndDropsEmpty() {
        XCTAssertEqual(
            SourceFilterMatching.normalizedPatterns(["  *.mov ", "", "   ", "*.wav"]),
            ["*.mov", "*.wav"])
    }
}
