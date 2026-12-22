import XCTest
@testable import PushEngage

final class IAMWebViewUtilRegexCostTests: XCTestCase {

    private let hostileSize = 64 * 1024
    private let budget: TimeInterval = 0.5

    private func hostile(_ token: String) -> String {
        String(repeating: token, count: hostileSize / token.count)
    }

    private func preparationTime(_ html: String) -> TimeInterval {
        let start = CFAbsoluteTimeGetCurrent()
        _ = IAMWebViewUtil.prepareHtmlContent(html)
        return CFAbsoluteTimeGetCurrent() - start
    }

    func test_unclosedMetaTokens_prepareWithinBudget() {
        XCTAssertLessThan(preparationTime(hostile("<meta ")), budget)
    }

    func test_unclosedHeadTokens_prepareWithinBudget() {
        XCTAssertLessThan(preparationTime(hostile("<head ")), budget)
    }

    func test_unclosedHtmlTokens_prepareWithinBudget() {
        XCTAssertLessThan(preparationTime(hostile("<html ")), budget)
    }

    func test_viewportMetaWithAttributes_isStillDetected() {
        let html = #"<html><head><meta charset="utf-8"><meta data-x="1" name="viewport" content="width=device-width"></head><body>x</body></html>"#
        XCTAssertEqual(IAMWebViewUtil.ensureViewportMeta(html), html)
    }

    func test_headWithAttributes_getsViewportInsertedInside() {
        let html = #"<html><head lang="en" data-x="y"><title>t</title></head><body>x</body></html>"#
        let prepared = IAMWebViewUtil.ensureViewportMeta(html)
        XCTAssertTrue(prepared.hasPrefix(#"<html><head lang="en" data-x="y">"#))
        XCTAssertEqual(prepared.components(separatedBy: #"name="viewport""#).count - 1, 1)
    }

    func test_htmlWithAttributesAndNoHead_getsHeadInsertedAfterIt() {
        let html = #"<html lang="en"><p>x</p></html>"#
        let prepared = IAMWebViewUtil.ensureViewportMeta(html)
        XCTAssertTrue(prepared.hasPrefix(#"<html lang="en">"# + "\n<head>"))
    }
}
