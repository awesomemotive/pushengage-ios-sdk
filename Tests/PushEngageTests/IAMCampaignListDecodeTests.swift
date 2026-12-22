import XCTest
@testable import PushEngage

final class IAMCampaignListDecodeTests: XCTestCase {

    private static let suiteName = "IAMCampaignListDecodeTests"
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

    private func campaign(_ id: String, position: String = "center", priority: String = "1",
                          html: String? = "<html></html>") -> String {
        let htmlField = html.map { #""htmlContent":"\#($0)","# } ?? ""
        return #"{"id":"\#(id)","position":"\#(position)",\#(htmlField)"displayDuration":0,"shouldDismissOnTap":false,"priority":\#(priority),"trigger":{"type":"custom","event":"evt"}}"#
    }

    private func sync(data: String) -> Result<IAMCampaignSyncResult, Error>? {
        let metadata = #"{"error_code":0,"data":{"version":"v-9","site_id":1,"iam_status":"active","api":{"backend_cdn":"https://campaigns.example.com/p/v1/","iam_analytics":"https://analytics.example.com/p/v1/","backend":"","log":""}}}"#
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns/metadata", body: metadata)
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns?", body: #"{"error_code":0,"data":\#(data)}"#)
        var result: Result<IAMCampaignSyncResult, Error>?
        let done = expectation(description: "sync")
        service.syncCampaigns(siteKey: "site-key-1", storedVersion: nil) { syncResult in
            result = syncResult
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    func test_malformedCampaigns_areSkipped_andTheRestSync() throws {
        let list = "[" + [
            campaign("good-1"),
            campaign("bad-priority", priority: "40000"),
            campaign("good-2", position: "top"),
            campaign("bad-missing-html", html: nil),
            campaign("bad-position", position: "sideways"),
            #""not-a-campaign""#,
            campaign("good-3", position: "full")
        ].joined(separator: ",") + "]"

        let result = try XCTUnwrap(sync(data: list)).get()

        XCTAssertEqual(result.campaigns.map(\.id), ["good-1", "good-2", "good-3"])
        XCTAssertEqual(result.version, "v-9")
    }

    func test_malformedCampaignWithoutId_doesNotTakeTheNextCampaignWithIt() throws {
        let noId = #"{"position":"center","htmlContent":"<p>x</p>","trigger":{"type":"custom","event":"evt"}}"#
        let nullId = #"{"id":null,"position":"center","htmlContent":"<p>x</p>","trigger":{"type":"custom","event":"evt"}}"#
        let list = "[" + [campaign("good-1"), noId, campaign("good-2"), nullId, campaign("good-3"), noId].joined(separator: ",") + "]"
        let result = try XCTUnwrap(sync(data: list)).get()
        XCTAssertEqual(result.campaigns.map(\.id), ["good-1", "good-2", "good-3"])
    }

    func test_allCampaignsMalformed_syncsAnEmptyList() throws {
        let list = "[" + campaign("bad-priority", priority: "40000") + "," + campaign("bad-position", position: "sideways") + "]"
        let result = try XCTUnwrap(sync(data: list)).get()
        XCTAssertEqual(result.campaigns.count, 0)
        XCTAssertEqual(result.version, "v-9")
    }

    func test_wellFormedList_isUnchanged() throws {
        let list = "[" + campaign("a") + "," + campaign("b", position: "bottom", priority: "3") + "]"
        let result = try XCTUnwrap(sync(data: list)).get()
        XCTAssertEqual(result.campaigns.map(\.id), ["a", "b"])
        XCTAssertEqual(result.campaigns.map(\.priority), [1, 3])
    }

    func test_dataThatIsNotAList_stillFailsTheSync() throws {
        let result = try XCTUnwrap(sync(data: #"{"id":"x"}"#))
        XCTAssertThrowsError(try result.get())
    }
}
