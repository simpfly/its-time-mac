import XCTest
@testable import itstime

final class TextAlertChecklistParserTests: XCTestCase {
    func testNumberedChecklist() {
        let input = """
        1. 喝一杯温水
        2. 远眺窗外 20 秒
        3. 活动肩颈
        """
        let result = TextAlertChecklistParser.parse(input)
        XCTAssertNotNil(result)
        XCTAssertNil(result?.header)
        XCTAssertEqual(result?.items.map(\.text), ["喝一杯温水", "远眺窗外 20 秒", "活动肩颈"])
    }

    func testDashChecklistWithHeader() {
        let input = """
        午休放松
        - 喝水
        - 拉伸
        """
        let result = TextAlertChecklistParser.parse(input)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.header, "午休放松")
        XCTAssertEqual(result?.items.map(\.text), ["喝水", "拉伸"])
    }

    func testCompactPrefixesWithoutSpace() {
        let input = """
        1.写周报
        -发邮件
        """
        let result = TextAlertChecklistParser.parse(input)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.items.map(\.text), ["写周报", "发邮件"])
    }

    func testPlainTextAndDecimalNotTreatedAsChecklist() {
        XCTAssertNil(TextAlertChecklistParser.parse("起身喝杯水，远眺放松一下"))
        XCTAssertNil(TextAlertChecklistParser.parse("3.14 版本发布"))
        XCTAssertNil(TextAlertChecklistParser.parse("-"))
    }
}
