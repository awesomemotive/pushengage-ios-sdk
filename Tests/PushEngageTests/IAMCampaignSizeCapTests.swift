import XCTest
@testable import PushEngage

final class IAMCampaignSizeCapTests: XCTestCase {
    private var repository: IAMRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        repository = IAMRepository()
        try repository.replaceAllMessages([])
    }

    override func tearDown() {
        try? repository.replaceAllMessages([])
        repository = nil
        super.tearDown()
    }

    private func campaign(_ id: String, html: String = "<p>hi</p>",
                          triggerParameters: [String: String]? = nil) -> IAMMessageResponse {
        IAMMessageResponse(id: id, position: .center, htmlContent: html, displayDuration: 0,
                           shouldDismissOnTap: false, actions: [:], startDate: nil, endDate: nil,
                           priority: 1, audience: nil, frequency: nil,
                           trigger: IAMTriggerCondition(type: "custom", event: "evt", parameters: triggerParameters))
    }

    private func storedIds() throws -> [String] {
        try repository.fetchAllMessages().map(\.id).sorted()
    }

    func test_campaignWithHtmlOverOneMegabyte_isDropped_andTheRestAreStored() throws {
        let big = String(repeating: "x", count: 1_000_001)
        try repository.replaceAllMessages([campaign("small-1"), campaign("huge", html: big), campaign("small-2")])
        XCTAssertEqual(try storedIds(), ["small-1", "small-2"])
    }

    func test_sizeIsCountedInUTF8Bytes() throws {
        let twoByteChars = String(repeating: "é", count: 500_001)
        try repository.replaceAllMessages([campaign("multibyte", html: twoByteChars), campaign("small")])
        XCTAssertEqual(try storedIds(), ["small"])
    }

    func test_sizeCountsTheRuleFieldsToo() throws {
        let html = String(repeating: "x", count: 600_000)
        let parameters = ["k": String(repeating: "y", count: 500_000)]
        try repository.replaceAllMessages([campaign("rules-heavy", html: html, triggerParameters: parameters),
                                           campaign("small")])
        XCTAssertEqual(try storedIds(), ["small"])
    }

    func test_oversizedUpdate_removesTheStoredSmallerVersion() throws {
        try repository.replaceAllMessages([campaign("c-1"), campaign("c-2")])
        try repository.replaceAllMessages([campaign("c-1", html: String(repeating: "x", count: 1_000_001)), campaign("c-2")])
        XCTAssertEqual(try storedIds(), ["c-2"])
    }

    func test_campaignExactlyAtTheLimit_isKept_andOneByteMoreIsDropped() throws {
        let base = IAMRepository.storedSizeBytes(campaign("edge", html: ""))
        let atLimit = campaign("at-limit", html: String(repeating: "x", count: IAMRepository.maxStoredCampaignBytes - base))
        let overLimit = campaign("over-limit", html: String(repeating: "x", count: IAMRepository.maxStoredCampaignBytes - base + 1))
        XCTAssertEqual(IAMRepository.storedSizeBytes(atLimit), IAMRepository.maxStoredCampaignBytes)
        try repository.replaceAllMessages([atLimit, overLimit])
        XCTAssertEqual(try storedIds(), ["at-limit"])
    }

    func test_normalCampaigns_areUnchanged() throws {
        let samples = IAMController.mockMessages()
        try repository.replaceAllMessages(samples)
        XCTAssertEqual(try storedIds(), samples.map(\.id).sorted())
    }
}
