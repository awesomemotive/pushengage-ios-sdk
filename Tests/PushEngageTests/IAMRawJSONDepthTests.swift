import XCTest
@testable import PushEngage

final class IAMRawJSONDepthTests: XCTestCase {

    private static let suiteName = "IAMRawJSONDepthTests"
    private var service: IAMNetworkServiceImpl!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        let configuration = IAMConfiguration()
        configuration.siteKey = "site-key-1"
        configuration.environment = .staging
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [IAMURLProtocolStub.self]
        IAMURLProtocolStub.reset()
        service = IAMNetworkServiceImpl(session: URLSession(configuration: sessionConfiguration),
                                        prefs: IAMPrefs(defaults: defaults),
                                        configuration: configuration)
    }

    override func tearDown() {
        IAMURLProtocolStub.reset()
        UserDefaults(suiteName: Self.suiteName)?.removePersistentDomain(forName: Self.suiteName)
        super.tearDown()
    }

    private func nestedArray(depth: Int) -> String {
        String(repeating: "[", count: depth) + "1" + String(repeating: "]", count: depth)
    }

    private func sync(audience: String = "null", triggerConditions: String = "null") -> Result<IAMCampaignSyncResult, Error>? {
        let metadata = #"{"error_code":0,"data":{"version":"v-9","site_id":1,"iam_status":"active","api":{"backend_cdn":"https://campaigns.example.com/p/v1/","iam_analytics":"https://analytics.example.com/p/v1/","backend":"","log":""}}}"#
        let campaigns = """
        {"error_code":0,"data":[{"id":"c-1","position":"center","htmlContent":"<html></html>","displayDuration":0,"shouldDismissOnTap":false,"priority":1,"audience":\(audience),"trigger":{"type":"custom","event":"evt","conditions":\(triggerConditions)}},{"id":"c-2","position":"top","htmlContent":"<html></html>","displayDuration":0,"shouldDismissOnTap":false,"priority":1,"trigger":{"type":"custom","event":"evt"}}]}
        """
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns/metadata", body: metadata)
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns?", body: campaigns)
        var result: Result<IAMCampaignSyncResult, Error>?
        let done = expectation(description: "sync")
        service.syncCampaigns(siteKey: "site-key-1", storedVersion: nil) { syncResult in
            result = syncResult
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    func test_decode_nestingAtLimit_succeeds() {
        XCTAssertNoThrow(try JSONDecoder().decode(IAMRawJSON.self, from: Data(nestedArray(depth: 64).utf8)))
    }

    func test_decode_nestingBeyondLimit_throwsDecodingError() {
        XCTAssertThrowsError(try JSONDecoder().decode(IAMRawJSON.self, from: Data(nestedArray(depth: 65).utf8))) { error in
            XCTAssertTrue(error is DecodingError)
        }
    }

    func test_sync_moderatelyNestedAudience_succeeds() throws {
        let result = try XCTUnwrap(sync(audience: nestedArray(depth: 20)))
        XCTAssertEqual(try result.get().campaigns.map(\.id), ["c-1", "c-2"])
    }

    func test_sync_deeplyNestedAudience_dropsOnlyThatCampaignWithoutCrashing() throws {
        let result = try XCTUnwrap(sync(audience: nestedArray(depth: 500)))
        XCTAssertEqual(try result.get().campaigns.map(\.id), ["c-2"])
    }

    func test_sync_deeplyNestedTriggerConditions_dropsOnlyThatCampaignWithoutCrashing() throws {
        let result = try XCTUnwrap(sync(triggerConditions: nestedArray(depth: 500)))
        XCTAssertEqual(try result.get().campaigns.map(\.id), ["c-2"])
    }
}
