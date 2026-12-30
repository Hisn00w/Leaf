import XCTest
@testable import Leaf

final class TypographyTests: XCTestCase {
    func testTypographyScaleHasNoDuplicateOrOutOfOrderSizes() {
        let styles: [LeafTextStyle] = [.micro, .caption, .footnote, .callout, .body, .title3, .title2, .heading, .pageTitle, .display, .hero]
        XCTAssertEqual(styles.map(\.pointSize), [9, 10, 11, 12, 13, 15, 17, 20, 24, 28, 36])
        XCTAssertEqual(Set(styles.map(\.pointSize)).count, styles.count)
        XCTAssertEqual(styles.map(\.pointSize), styles.map(\.pointSize).sorted())
    }
}
