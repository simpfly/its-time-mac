import XCTest
@testable import itstime

final class LinkMetadataServiceTests: XCTestCase {

    func testExtractTitleFromStandardTitleTag() {
        let html = """
        <!doctype html>
        <html>
        <head>
            <meta charset="utf-8">
            <title>
                【手部放松】每天5分钟手指操 &amp; 缓解疲劳_哔哩哔哩_bilibili
            </title>
        </head>
        <body></body>
        </html>
        """
        let title = LinkMetadataService.extractTitle(fromHTML: html)
        XCTAssertEqual(title, "【手部放松】每天5分钟手指操 & 缓解疲劳_哔哩哔哩_bilibili")
    }

    func testExtractTitleFallsBackToOGTitle() {
        let html1 = #"<head><title>   </title><meta property="og:title" content="OpenGraph &#39;Demo&#39; Title"></head>"#
        XCTAssertEqual(LinkMetadataService.extractTitle(fromHTML: html1), "OpenGraph 'Demo' Title")

        let html2 = #"<head><meta content="Reversed Attr &#x26; Title" property="og:title"></head>"#
        XCTAssertEqual(LinkMetadataService.extractTitle(fromHTML: html2), "Reversed Attr & Title")
    }

    func testExtractTitleReturnsNilWhenMissing() {
        let html = "<html><head><meta charset=\"utf-8\"></head><body>No title</body></html>"
        XCTAssertNil(LinkMetadataService.extractTitle(fromHTML: html))
    }

    func testNormalizedWebURLValidation() {
        XCTAssertNil(LinkMetadataService.normalizedWebURL(from: ""))
        XCTAssertNil(LinkMetadataService.normalizedWebURL(from: "https://"))
        XCTAssertNil(LinkMetadataService.normalizedWebURL(from: "abc"))

        XCTAssertEqual(
            LinkMetadataService.normalizedWebURL(from: "https://www.bilibili.com/video/BV11T4y1h73B/")?.absoluteString,
            "https://www.bilibili.com/video/BV11T4y1h73B/"
        )
        XCTAssertEqual(
            LinkMetadataService.normalizedWebURL(from: "zoom.us/j/123")?.absoluteString,
            "https://zoom.us/j/123"
        )
        XCTAssertEqual(
            LinkMetadataService.normalizedWebURL(from: "http://localhost:3000")?.absoluteString,
            "http://localhost:3000"
        )
    }

    func testScheduleTaskURLTitleCodableBackwardCompatibility() throws {
        // 1. 模拟旧版本 JSON（不包含 urlTitle 字段）
        let legacyTask = ScheduleTask(
            name: "手指操",
            trigger: .countdown(totalSeconds: 300),
            action: .openURL(urlString: "https://www.bilibili.com/video/BV11T4y1h73B/")
        )
        let data = try JSONEncoder().encode(legacyTask)
        var jsonObj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        jsonObj.removeValue(forKey: "urlTitle")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObj)

        let decodedLegacy = try JSONDecoder().decode(ScheduleTask.self, from: legacyData)
        XCTAssertNil(decodedLegacy.urlTitle)

        // 2. 包含 urlTitle 的新版本 JSON
        let newTask = ScheduleTask(
            name: "手指操",
            trigger: .countdown(totalSeconds: 300),
            action: .openURL(urlString: "https://www.bilibili.com/video/BV11T4y1h73B/"),
            urlTitle: "每天5分钟手指操_哔哩哔哩_bilibili"
        )
        let newData = try JSONEncoder().encode(newTask)
        let decodedNew = try JSONDecoder().decode(ScheduleTask.self, from: newData)
        XCTAssertEqual(decodedNew.urlTitle, "每天5分钟手指操_哔哩哔哩_bilibili")
    }

    func testExtractFaviconURL() {
        let base = URL(string: "https://www.bilibili.com/video/BV11T4y1h73B/")!

        let html1 = #"<head><link rel="shortcut icon" href="//www.bilibili.com/favicon.ico"></head>"#
        XCTAssertEqual(
            LinkMetadataService.extractFaviconURL(fromHTML: html1, baseURL: base)?.absoluteString,
            "https://www.bilibili.com/favicon.ico"
        )

        let html2 = #"<head><link href="/assets/icon.png" rel="icon"></head>"#
        XCTAssertEqual(
            LinkMetadataService.extractFaviconURL(fromHTML: html2, baseURL: base)?.absoluteString,
            "https://www.bilibili.com/assets/icon.png"
        )

        let html3 = #"<head><link rel="icon" href="data:image/svg+xml,<svg></svg>"></head>"#
        XCTAssertNil(LinkMetadataService.extractFaviconURL(fromHTML: html3, baseURL: base))
    }
}
