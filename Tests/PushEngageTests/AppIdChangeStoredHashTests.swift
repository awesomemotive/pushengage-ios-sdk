import XCTest
@testable import PushEngage
@testable import PushEngageExtension

/// Answers every request except subscriber/add, which never gets a reply: the app was closed
/// (or the network dropped) before registration on the new App ID finished.
private final class NoAddReplyServer: NetworkRouterType {
    private let lock = NSLock()
    private var log: [String] = []

    var requests: [String] { lock.lock(); defer { lock.unlock() }; return log }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        let reply: String
        let entry: String
        switch route {
        case .updateSubscriberStatus(let body):
            entry = "status(\(body.isUnSubscribed.map(String.init) ?? "nil"))"
            reply = #"{"error_code":0}"#
        case .subscriberSync(let siteKey):
            entry = "sync(\(siteKey))"
            reply = #"{"error_code":0,"data":{"site_id":2,"site_status":"active"}}"#
        case .addSubscriber:
            lock.lock(); log.append("add"); lock.unlock()
            return
        default:
            entry = "other"
            reply = #"{"error_code":0}"#
        }
        lock.lock(); log.append(entry); lock.unlock()
        DispatchQueue.global().async { completion(.success(Data(reply.utf8))) }
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func cancel() {}
}

/// App ID changes against the real `UserDefaultManager`, whose `subscriberHash` setter ignores
/// an empty value once a hash is stored. `AppIdChangeTests` uses a mock without that rule.
final class AppIdChangeStoredHashTests: XCTestCase {

    private var suiteName: String!
    private var storage: UserDefaults!
    private var defaults: UserDefaultManager!
    private var server: NoAddReplyServer!
    private var previousInAppSiteKey: String?

    override func setUp() {
        super.setUp()
        IAMController.shared.notificationPermissionReader = { completion in completion(true) }
        previousInAppSiteKey = IAMConfiguration.shared.siteKey
        suiteName = "com.pushengage.tests.\(UUID().uuidString)"
        storage = UserDefaults(suiteName: suiteName)
        defaults = UserDefaultManager(userDefaults: storage)
        defaults.siteKey = "app-A"
        defaults.subscriberHash = "hash-A"
        defaults.deviceToken = "device-token"
        defaults.notificationPermissionState = .granted
        defaults.save(object: SyncAPIData(), for: UserDefaultConstant.pushEngageSyncApi)
        defaults.mergeSubscriberFields(["email": "a@example.test"])
        server = NoAddReplyServer()
    }

    override func tearDown() {
        IAMConfiguration.shared.siteKey = previousInAppSiteKey
        IAMController.shared.notificationPermissionReader = IAMController.systemNotificationPermissionReader
        storage.removePersistentDomain(forName: suiteName)
        server = nil
        defaults = nil
        storage = nil
        super.tearDown()
    }

    private func makeManager() -> PEManager {
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let subscriber = SubscriberServiceManager(datasourceProtocol: datasource,
                                                  networkRouter: server,
                                                  userDefault: defaults)
        let manager = PEManager(applicationService: MockApplicationService(),
                                notificationService: MockNotificationService(),
                                subscriberService: subscriber,
                                userDefaultService: defaults,
                                notificationLifeCycleService: MockNotificationLifeCycleService(),
                                triggerCamapaiginService: MockTriggerCampaignManager())
        manager.inAppSiteReset = {}
        manager.inAppAppOpenOrSync = {}
        return manager
    }

    private func settle(upTo seconds: TimeInterval = 5, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    func test_appIdChange_clearsThePreviousSitesStoredHash() {
        let sut = makeManager()

        sut.setAppId(key: "app-B")

        XCTAssertEqual(defaults.subscriberHash, "",
                       "The previous site's subscriber hash must not outlive an App ID change")
        XCTAssertEqual(defaults.subscriberFields, [:])
    }

    /// QA's case: switch the App ID, close the app before registration on the new site
    /// finishes, then open it again. The relaunch must not carry on with the old site's
    /// subscriber as if it belonged to the new one.
    func test_appIdChange_thenRelaunchBeforeRegistrationFinishes_keepsNoOldHash() {
        let first = makeManager()
        first.setAppId(key: "app-B")
        settle { self.server.requests.contains("add") }
        XCTAssertTrue(server.requests.contains("add"), "requests: \(server.requests)")

        let relaunched = makeManager()
        relaunched.setAppId(key: "app-B")

        XCTAssertEqual(defaults.siteKey, "app-B")
        XCTAssertEqual(defaults.subscriberHash, "",
                       "After the relaunch the device still holds the previous site's hash")
    }

    func test_subscriberHash_emptyWriteIsStillIgnoredOutsideAnAppIdChange() {
        defaults.subscriberHash = ""
        XCTAssertEqual(defaults.subscriberHash, "hash-A")
    }
}
