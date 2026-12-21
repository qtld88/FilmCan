import XCTest
@testable import FilmCan

final class DuplicatePromptSheetTests: XCTestCase {
    func test_counterPreview_putsCounterBeforeExtension() {
        XCTAssertEqual(DuplicatePromptSheet.counterPreviewName(fileName: "A001C003.mov", template: "_001"), "A001C003_001.mov")
    }

    func test_counterPreview_folderOrNoExtension() {
        XCTAssertEqual(DuplicatePromptSheet.counterPreviewName(fileName: "CLIPS", template: "-001"), "CLIPS-001")
    }
}
