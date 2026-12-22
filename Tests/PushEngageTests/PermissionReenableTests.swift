import XCTest
@testable import PushEngage
@testable import PushEngageExtension

private final class SubscriberServer: NetworkRouterType {
    private let lock = NSLock()
    private var unsubscribed = 0
    private var log: [String] = []
    private var knowsDevice: Bool

    init(knowsDevice: Bool) { self.knowsDevice = knowsDevice }

    var hasUnsubscribed: Int { lock.lock(); defer { lock.unlock() }; return unsubscribed }
    var requests: [String] { lock.lock(); defer { lock.unlock() }; return log }

    func forgetDevice() { lock.lock(); knowsDevice = false; lock.unlock() }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        lock.lock()
        let result: Result<Data, PEError>
        switch route {
        case .subscriberSync:
            log.append("sync")
            result = .success(Data(#"{"error_code":0}"#.utf8))
        case .addSubscriber:
            log.append("add")
            if !knowsDevice {
                knowsDevice = true
                unsubscribed = 0
            }
            result = .success(Data(#"{"error_code":0,"data":{"subscriber_hash":"hash-1"}}"#.utf8))
        case .updateSubscriberStatus(let body):
            log.append("status(\(body.isUnSubscribed.map(String.init) ?? "nil"))")
            if knowsDevice {
                if let value = body.isUnSubscribed { unsubscribed = value }
                result = .success(Data(#"{"error_code":0}"#.utf8))
            } else {
                result = .failure(.invalidStatusCode("Not Found", 404))
            }
        default:
            result = .success(Data(#"{"error_code":0}"#.utf8))
        }
        lock.unlock()
        DispatchQueue.global().async { completion(result) }
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func cancel() {}
}

final class PermissionReenableTests: XCTestCase {

    private var managers: [PEManager] = []

    override func setUp() {
        super.setUp()
        IAMController.shared.notificationPermissionReader = { completion in completion(true) }
    }

    override func tearDown() {
        managers.removeAll()
        IAMController.shared.notificationPermissionReader = IAMController.systemNotificationPermissionReader
        super.tearDown()
    }

    private struct Harness {
        let server: SubscriberServer
        let defaults: MockUserDefaultsService
        let notifications: MockNotificationService
    }

    private func makeHarness(deleteOnDisable: Bool, hash: String = "hash-1",
                             serverKnowsDevice: Bool = true) -> Harness {
        let server = SubscriberServer(knowsDevice: serverKnowsDevice)
        let defaults = MockUserDefaultsService()
        defaults._setSiteStatus(SiteStatus.active.rawValue)
        defaults._setIsDeleteSubscriberOnDisable(deleteOnDisable)
        defaults.notificationPermissionState = .granted
        defaults.ispermissionAlerted = true
        defaults.isSubscriberDeleted = false
        defaults.subscriberHash = hash
        defaults.siteKey = "site-key"
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let subscriber = SubscriberServiceManager(datasourceProtocol: datasource,
                                                  networkRouter: server,
                                                  userDefault: defaults)
        let notifications = MockNotificationService()
        notifications.notificationPermissionStatus.value = .granted
        managers.append(PEManager(applicationService: MockApplicationService(),
                                  notificationService: notifications,
                                  subscriberService: subscriber,
                                  userDefaultService: defaults,
                                  notificationLifeCycleService: MockNotificationLifeCycleService(),
                                  triggerCamapaiginService: MockTriggerCampaignManager()))
        return Harness(server: server, defaults: defaults, notifications: notifications)
    }

    private func settle(upTo seconds: TimeInterval = 5, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private func turnOffThenOn(_ harness: Harness) {
        harness.notifications.notificationPermissionStatus.value = .denied
        settle { harness.server.requests.contains("status(1)") }
        harness.notifications.notificationPermissionStatus.value = .granted
        settle { harness.server.requests.count > 2 && !harness.defaults.isSubscriberDeleted }
    }

    func test_deleteOnDisable_reenablingNotifications_subscribesTheDeviceOnTheServerAgain() {
        let harness = makeHarness(deleteOnDisable: true)
        turnOffThenOn(harness)

        XCTAssertEqual(harness.server.hasUnsubscribed, 0, "the server kept the device unsubscribed")
        XCTAssertEqual(harness.server.requests.filter { $0.hasPrefix("status") }, ["status(1)", "status(0)"])
        XCTAssertFalse(harness.server.requests.contains("add"), "a known device needs a status update, not a re-add")
        XCTAssertFalse(harness.defaults.isSubscriberDeleted)
    }

    func test_withoutDeleteOnDisable_reenablingNotifications_subscribesTheDeviceOnTheServerAgain() {
        let harness = makeHarness(deleteOnDisable: false)
        turnOffThenOn(harness)

        XCTAssertEqual(harness.server.hasUnsubscribed, 0)
        XCTAssertEqual(harness.server.requests.filter { $0.hasPrefix("status") }, ["status(1)", "status(0)"])
        XCTAssertFalse(harness.defaults.isSubscriberDeleted)
    }

    func test_deleteOnDisable_deviceTheServerNoLongerHas_isAddedAgain() {
        let harness = makeHarness(deleteOnDisable: true)
        harness.notifications.notificationPermissionStatus.value = .denied
        settle { harness.server.requests.contains("status(1)") }
        harness.server.forgetDevice()

        harness.notifications.notificationPermissionStatus.value = .granted
        settle { harness.server.requests.contains("add") && !harness.defaults.isSubscriberDeleted }

        XCTAssertTrue(harness.server.requests.contains("status(0)"))
        XCTAssertTrue(harness.server.requests.contains("add"), "a 404 on the status update must fall back to a re-add")
        XCTAssertEqual(harness.server.hasUnsubscribed, 0)
        XCTAssertFalse(harness.defaults.isSubscriberDeleted)
    }

    func test_manuallyUnsubscribed_reenablingNotifications_keepsTheDeviceUnsubscribed() {
        for deleteOnDisable in [false, true] {
            let harness = makeHarness(deleteOnDisable: deleteOnDisable)
            harness.defaults.isManuallyUnsubscribed = true
            harness.defaults.isSubscriberDeleted = true

            harness.notifications.notificationPermissionStatus.value = .denied
            settle { harness.server.requests.contains("status(1)") }
            harness.notifications.notificationPermissionStatus.value = .granted
            settle(upTo: 1) { false }

            XCTAssertFalse(harness.server.requests.contains("status(0)"),
                           "deleteOnDisable=\(deleteOnDisable): a user who tapped Unsubscribe was subscribed again")
            XCTAssertFalse(harness.server.requests.contains("add"), "deleteOnDisable=\(deleteOnDisable)")
            XCTAssertEqual(harness.server.hasUnsubscribed, 1, "deleteOnDisable=\(deleteOnDisable)")
            XCTAssertTrue(harness.defaults.isManuallyUnsubscribed)
            XCTAssertTrue(harness.defaults.isSubscriberDeleted, "the app must keep reporting unsubscribed")
        }
    }

    func test_manuallyUnsubscribed_directGrantedStatusUpdate_isNotSent() {
        let harness = makeHarness(deleteOnDisable: false)
        harness.defaults.isManuallyUnsubscribed = true
        harness.defaults.isSubscriberDeleted = true
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let subscriber = SubscriberServiceManager(datasourceProtocol: datasource,
                                                  networkRouter: harness.server,
                                                  userDefault: harness.defaults)

        subscriber.updateSettingPermission(status: .granted)
        settle(upTo: 1) { false }

        XCTAssertTrue(harness.server.requests.contains("sync"))
        XCTAssertFalse(harness.server.requests.contains("status(0)"))
        XCTAssertTrue(harness.defaults.isSubscriberDeleted)
    }

    func test_deviceThatNeverRegistered_reenablingNotifications_addsTheSubscriber() {
        let harness = makeHarness(deleteOnDisable: true, hash: "", serverKnowsDevice: false)
        harness.defaults.isSubscriberDeleted = true
        harness.defaults.notificationPermissionState = .denied
        harness.notifications.notificationPermissionStatus.value = .denied

        harness.notifications.notificationPermissionStatus.value = .granted
        settle { harness.server.requests.contains("add") && !harness.defaults.isSubscriberDeleted }

        XCTAssertTrue(harness.server.requests.contains("add"))
        XCTAssertFalse(harness.server.requests.contains { $0.hasPrefix("status") },
                       "without a subscriber hash there is no device to update")
        XCTAssertFalse(harness.defaults.isSubscriberDeleted)
    }
}
