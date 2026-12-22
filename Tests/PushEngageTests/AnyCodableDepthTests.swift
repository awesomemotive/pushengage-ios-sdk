import XCTest
@testable import PushEngage
@testable import PushEngageExtension

final class AnyCodableDepthTests: XCTestCase {

    override func tearDown() {
        StubURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func nestedObject(depth: Int) -> String {
        String(repeating: #"{"a":"#, count: depth) + "1" + String(repeating: "}", count: depth)
    }

    private func fetchSubscriberDetails(withNestedFieldDepth depth: Int) -> SubscriberDetailsData? {
        let router = Router(session: URLSession.stubbedSession())
        let defaults = MockUserDefaultsService()
        defaults.subscriberHash = "hash-1"
        let sut = SubscriberServiceManager(datasourceProtocol: MockDataSource(),
                                           networkRouter: router,
                                           userDefault: defaults)
        let body = Data((#"{"error_code":0,"data":{"city":"x","k":"# + nestedObject(depth: depth) + "}}").utf8)
        StubURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        var result: SubscriberDetailsData?
        let done = expectation(description: "subscriber details")
        sut.getSubscriber(for: ["k"]) { data, _ in
            result = data
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    func test_decode_nestingAtLimit_succeeds() throws {
        let value = try JSONDecoder().decode(AnyCodable.self, from: Data(nestedObject(depth: 64).utf8))
        XCTAssertNotNil(value.value as? [String: Any])
    }

    func test_decode_nestingBeyondLimit_throwsDecodingError() {
        XCTAssertThrowsError(try JSONDecoder().decode(AnyCodable.self, from: Data(nestedObject(depth: 65).utf8))) { error in
            XCTAssertTrue(error is DecodingError)
        }
    }

    func test_subscriberDetails_moderatelyNestedField_isKept() {
        let data = fetchSubscriberDetails(withNestedFieldDepth: 20)
        XCTAssertEqual(data?.rawFields["city"] as? String, "x")
        XCTAssertNotNil(data?.rawFields["k"])
    }

    func test_subscriberDetails_deeplyNestedField_isDroppedWithoutCrashing() {
        let data = fetchSubscriberDetails(withNestedFieldDepth: 300)
        XCTAssertEqual(data?.rawFields["city"] as? String, "x")
        XCTAssertNil(data?.rawFields["k"])
    }

    func test_pushPostback_deeplyNested_parsesOnSmallStackThreadWithoutCrashing() {
        let postback = try! JSONSerialization.jsonObject(with: Data(nestedObject(depth: 300).utf8))
        let userInfo: [AnyHashable: Any] = [
            "aps": ["content-available": 1],
            "pe": ["tag": "T", "rf": 1, "pb": postback]
        ]
        let done = expectation(description: "parsed on worker thread")
        let thread = Thread {
            _ = PENotification(userInfo: userInfo)
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 30)
    }
}
