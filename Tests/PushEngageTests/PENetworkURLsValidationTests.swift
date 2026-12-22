import XCTest
@testable import PushEngageExtension

final class PENetworkURLsValidationTests: XCTestCase {

    private var savedSharedSyncData: Any?

    override func setUp() {
        super.setUp()
        savedSharedSyncData = UserDefaults.shared?.object(forKey: UserDefaultConstant.pushEngageSyncApi)
    }

    override func tearDown() {
        if let savedSharedSyncData {
            UserDefaults.shared?.set(savedSharedSyncData, forKey: UserDefaultConstant.pushEngageSyncApi)
        } else {
            UserDefaults.shared?.removeObject(forKey: UserDefaultConstant.pushEngageSyncApi)
        }
        super.tearDown()
    }

    private func syncData(backendCdn: String) -> SyncAPIData {
        let json = Data(#"{"site_id":1,"api":{"backend_cdn":"\#(backendCdn)"}}"#.utf8)
        return try! JSONDecoder().decode(SyncAPIData.self, from: json)
    }

    private func resolvedCdn(for persisted: String, environment: PEEnvironment = .production) -> String {
        let userDefaults = UserDefaultManager(userDefaults: makeSuite("pe-cdn-validation-\(UUID().uuidString)"))
        userDefaults.environment = environment
        userDefaults.save(object: syncData(backendCdn: persisted), for: UserDefaultConstant.pushEngageSyncApi)
        return PENetworkURLs.backendCdnBaseURL(userDefaults)
    }

    func test_validHttpsHost_isUsed() {
        XCTAssertEqual(resolvedCdn(for: "https://cdn.custom.test/p/v1/"), "https://cdn.custom.test/p/v1/")
    }

    func test_emptyHost_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: ""), PENetworkURLs.productionBackendCdnURL)
    }

    func test_httpHost_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "http://cdn.custom.test/p/v1/"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_ftpHost_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "ftp://cdn.custom.test/p/v1/"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_malformedHost_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "not a url"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_httpsWithoutHost_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "https://"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_hostWithQuery_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "https://cdn.custom.test/p/v1/?x=1"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_hostWithFragment_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "https://cdn.custom.test/p/v1/#x"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_hostWithEmptyQueryMarker_fallsBackToDefault() {
        XCTAssertEqual(resolvedCdn(for: "https://cdn.custom.test/p/v1/?"), PENetworkURLs.productionBackendCdnURL)
    }

    func test_emptyHost_inStaging_fallsBackToStagingDefault() {
        XCTAssertEqual(resolvedCdn(for: "", environment: .staging), PENetworkURLs.stagingBackendCdnURL)
    }

    func test_subscriberSyncRequest_withPersistedEmptyHost_isBuiltAgainstDefault() throws {
        UserDefaultManager().save(object: syncData(backendCdn: ""), for: UserDefaultConstant.pushEngageSyncApi)
        let request = try PERouter.subscriberSync(siteKey: "site-key-1").asURLRequest()
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertNotNil(request.url?.host)
    }
}
