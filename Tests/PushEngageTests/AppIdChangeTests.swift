import XCTest
@testable import PushEngage
@testable import PushEngageExtension

private final class AppIdServer: NetworkRouterType {
    private let lock = NSLock()
    private var log: [String] = []
    private var unsubscribedBySite: [String: Bool] = ["app-A": false]
    private let defaults: MockUserDefaultsService

    init(defaults: MockUserDefaultsService) { self.defaults = defaults }

    var requests: [String] { lock.lock(); defer { lock.unlock() }; return log }

    func isUnsubscribed(on site: String) -> Bool? { lock.lock(); defer { lock.unlock() }; return unsubscribedBySite[site] }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        let appIdHeader = defaults.siteKey ?? "nil"
        let reply: String
        let entry: String
        switch route {
        case .updateSubscriberStatus(let body):
            entry = "status(\(body.isUnSubscribed.map(String.init) ?? "nil"))@\(appIdHeader)"
            lock.lock(); unsubscribedBySite[appIdHeader] = body.isUnSubscribed == 1; lock.unlock()
            reply = #"{"error_code":0}"#
        case .subscriberSync(let siteKey):
            entry = "sync(\(siteKey))"
            reply = #"{"error_code":0,"data":{"site_id":2,"site_status":"active"}}"#
        case .addSubscriber:
            entry = "add@\(appIdHeader)"
            lock.lock()
            if unsubscribedBySite[appIdHeader] == nil { unsubscribedBySite[appIdHeader] = false }
            lock.unlock()
            reply = #"{"error_code":0,"data":{"subscriber_hash":"hash-\#(appIdHeader.dropFirst(4))"}}"#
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

final class AppIdChangeTests: XCTestCase {

    private var defaults: MockUserDefaultsService!
    private var server: AppIdServer!
    private var sut: PEManager!
    private var resetCount = 0

    override func setUp() {
        super.setUp()
        IAMController.shared.notificationPermissionReader = { completion in completion(true) }
        defaults = MockUserDefaultsService()
        defaults._setSiteStatus(SiteStatus.active.rawValue)
        defaults.notificationPermissionState = .granted
        defaults.ispermissionAlerted = true
        defaults.siteKey = "app-A"
        defaults.subscriberHash = "hash-A"
        defaults.save(object: SyncAPIData(), for: UserDefaultConstant.pushEngageSyncApi)
        defaults.mergeSubscriberFields(["email": "a@example.test"])
        server = AppIdServer(defaults: defaults)
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let subscriber = SubscriberServiceManager(datasourceProtocol: datasource,
                                                  networkRouter: server,
                                                  userDefault: defaults)
        sut = PEManager(applicationService: MockApplicationService(),
                        notificationService: MockNotificationService(),
                        subscriberService: subscriber,
                        userDefaultService: defaults,
                        notificationLifeCycleService: MockNotificationLifeCycleService(),
                        triggerCamapaiginService: MockTriggerCampaignManager())
        resetCount = 0
        previousInAppSiteKey = IAMConfiguration.shared.siteKey
        sut.inAppSiteReset = { [weak self] in self?.resetCount += 1 }
        sut.inAppAppOpenOrSync = {}
    }

    private var previousInAppSiteKey: String?

    override func tearDown() {
        IAMConfiguration.shared.siteKey = previousInAppSiteKey
        sut = nil
        server = nil
        defaults = nil
        IAMController.shared.notificationPermissionReader = IAMController.systemNotificationPermissionReader
        super.tearDown()
    }

    /// Runs the main run loop until `condition` holds or `seconds` pass, then 0.2 s more so
    /// that any extra request would show up. The limit only matters when the condition never
    /// holds: under load (a full suite run) registration can take several seconds, so a short
    /// limit made these tests fail without anything being wrong.
    private func settle(upTo seconds: TimeInterval = 15, until condition: () -> Bool = { false }) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    /// Registration on `site` is over: the add returned its hash and the follow-up
    /// "mark active" status write reached the server.
    private func registered(on site: String) -> Bool {
        defaults.subscriberHash == "hash-\(site.dropFirst(4))"
            && server.requests.contains("status(0)@\(site)")
    }

    private var siteCacheExists: Bool {
        defaults.getObject(for: SyncAPIData.self, key: UserDefaultConstant.pushEngageSyncApi) != nil
    }

    func test_sameAppId_keepsTheSubscriber() {
        sut.setAppId(key: "app-A")
        settle(upTo: 0.5)

        XCTAssertEqual(defaults.subscriberHash, "hash-A")
        XCTAssertTrue(siteCacheExists)
        XCTAssertEqual(server.requests, [])
        XCTAssertEqual(resetCount, 0)
    }

    func test_sameAppIdWithSurroundingSpaces_keepsTheSubscriber() {
        defaults.siteKey = " app-A "
        sut.setAppId(key: "app-A")
        settle(upTo: 0.5)

        XCTAssertEqual(defaults.subscriberHash, "hash-A")
        XCTAssertEqual(server.requests, [])
        XCTAssertEqual(resetCount, 0)
    }

    func test_firstAppId_sendsNoUnsubscribeAndClearsNothing() {
        defaults.siteKey = nil
        sut.setAppId(key: "app-B")
        settle(upTo: 0.5)

        XCTAssertEqual(defaults.subscriberHash, "hash-A")
        XCTAssertFalse(server.requests.contains { $0.hasPrefix("status") })
        XCTAssertEqual(resetCount, 0)
        XCTAssertEqual(defaults.siteKey, "app-B")
    }

    func test_emptyAppId_keepsTheStoredSite() {
        sut.setAppId(key: "  ")
        settle(upTo: 0.5)

        XCTAssertEqual(defaults.subscriberHash, "hash-A")
        XCTAssertEqual(server.requests, [])
        XCTAssertEqual(resetCount, 0)
    }

    func test_changedAppId_unsubscribesTheOldSiteBeforeClearingIt() {
        sut.setAppId(key: "app-B")
        settle { self.server.requests.contains { $0.hasPrefix("status") } }

        XCTAssertEqual(server.requests.first, "status(1)@app-A",
                       "the old site must be told first, with its own App ID")
        XCTAssertEqual(server.requests.filter { $0.hasPrefix("status") }.count, 1)
    }

    func test_changedAppId_clearsTheOldSitesDataOnTheDevice() {
        defaults.isSubscriberDeleted = false
        defaults.isManuallyUnsubscribed = false
        defaults.deviceToken = ""
        sut.setAppId(key: "app-B")
        settle(upTo: 0.5)

        XCTAssertEqual(defaults.subscriberHash, "")
        XCTAssertFalse(siteCacheExists)
        XCTAssertTrue(defaults.subscriberFields.isEmpty)
        XCTAssertFalse(defaults.isSubscriberDeleted)
        XCTAssertFalse(defaults.isManuallyUnsubscribed)
        XCTAssertEqual(defaults.siteKey, "app-B")
        XCTAssertEqual(resetCount, 1, "the old site's in-app data must be reset")
    }

    func test_changedAppId_manuallyUnsubscribedFlagIsCleared() {
        defaults.isManuallyUnsubscribed = true
        defaults.isSubscriberDeleted = true
        sut.setAppId(key: "app-B")
        settle(upTo: 0.5)

        XCTAssertFalse(defaults.isManuallyUnsubscribed)
        XCTAssertFalse(server.requests.contains { $0.hasPrefix("status") },
                       "an already unsubscribed device needs no unsubscribe")
    }

    func test_changedAppId_withATokenAndPermission_registersOnTheNewSite() {
        defaults.deviceToken = "TOKEN"
        sut.setAppId(key: "app-B")
        settle { self.defaults.subscriberHash == "hash-B" }

        XCTAssertEqual(defaults.subscriberHash, "hash-B", "requests: \(server.requests)")
        XCTAssertTrue(server.requests.contains("sync(app-B)"), "requests: \(server.requests)")
        XCTAssertTrue(server.requests.contains("add@app-B"), "requests: \(server.requests)")
        XCTAssertFalse(server.requests.contains("sync(app-A)"), "requests: \(server.requests)")
    }

    func test_changedAppId_withoutAToken_waitsForTheTokenToRegister() {
        defaults.deviceToken = ""
        sut.setAppId(key: "app-B")
        settle(upTo: 1)

        XCTAssertFalse(server.requests.contains { $0.hasPrefix("add") })
        XCTAssertEqual(defaults.subscriberHash, "")
    }

    func test_changedAppId_withoutPermission_doesNotRegister() {
        defaults.deviceToken = "TOKEN"
        defaults.notificationPermissionState = .denied
        sut.setAppId(key: "app-B")
        settle(upTo: 1)

        XCTAssertFalse(server.requests.contains { $0.hasPrefix("add") })
    }

    func test_changedAppIdTwice_resetsEachTime() {
        sut.setAppId(key: "app-B")
        settle(upTo: 0.5)
        sut.setAppId(key: "app-C")
        settle(upTo: 0.5)

        XCTAssertEqual(resetCount, 2)
        XCTAssertEqual(defaults.siteKey, "app-C")
    }

    func test_changedAppIdBackToAnEarlierSite_resubscribesTheDeviceThere() {
        defaults.deviceToken = "TOKEN"
        sut.setAppId(key: "app-B")
        settle { self.registered(on: "app-B") }
        XCTAssertTrue(registered(on: "app-B"), "precondition: registered on site B. requests: \(server.requests)")
        XCTAssertEqual(server.isUnsubscribed(on: "app-A"), true, "precondition: the first switch unsubscribed site A")

        sut.setAppId(key: "app-A")
        settle { self.registered(on: "app-A") && self.server.isUnsubscribed(on: "app-B") == true }

        XCTAssertEqual(defaults.subscriberHash, "hash-A")
        XCTAssertEqual(server.isUnsubscribed(on: "app-A"), false,
                       "the server ignores an add for a device it already has, so site A must be told it is subscribed")
        XCTAssertEqual(server.isUnsubscribed(on: "app-B"), true, "requests: \(server.requests)")
    }

    func test_changedAppIdToANewSite_registersWithoutLeavingItUnsubscribed() {
        defaults.deviceToken = "TOKEN"
        sut.setAppId(key: "app-B")
        settle { self.registered(on: "app-B") }

        XCTAssertTrue(registered(on: "app-B"), "requests: \(server.requests)")
        XCTAssertEqual(server.isUnsubscribed(on: "app-B"), false)
        XCTAssertFalse(server.requests.contains("status(1)@app-B"))
    }
}
