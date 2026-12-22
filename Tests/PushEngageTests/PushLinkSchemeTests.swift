import XCTest
@testable import PushEngage

final class PushLinkSchemeTests: XCTestCase {

    func test_lowercaseWebLinks_areUnchanged() {
        XCTAssertEqual(PEManager.webLink(from: "https://www.pushengage.com/"), "https://www.pushengage.com/")
        XCTAssertEqual(PEManager.webLink(from: "http://example.com/a?b=1"), "http://example.com/a?b=1")
    }

    func test_uppercaseOrMixedCaseSchemes_areWebLinksWithALowercaseScheme() {
        XCTAssertEqual(PEManager.webLink(from: "HTTPS://www.pushengage.com/"), "https://www.pushengage.com/")
        XCTAssertEqual(PEManager.webLink(from: "Http://Example.com/Path?Q=A"), "http://Example.com/Path?Q=A")
    }

    func test_nonWebLinks_areNotWebLinks() {
        XCTAssertNil(PEManager.webLink(from: "myapp://promo/42"))
        XCTAssertNil(PEManager.webLink(from: "Trigger"))
        XCTAssertNil(PEManager.webLink(from: "https:no-slashes"))
        XCTAssertNil(PEManager.webLink(from: ""))
        XCTAssertNil(PEManager.webLink(from: "httpsx://example.com"))
    }
}
