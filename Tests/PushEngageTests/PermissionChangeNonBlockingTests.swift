import XCTest
@testable import PushEngage
@testable import PushEngageExtension

private final class DelayedSyncRouter: NetworkRouterType {
    private let syncDelay: TimeInterval
    private let lock = NSLock()
    private var routes: [PERouter] = []
    var onUpdateStatus: (() -> Void)?

    init(syncDelay: TimeInterval) {
        self.syncDelay = syncDelay
    }

    var requestedRoutes: [PERouter] {
        lock.lock(); defer { lock.unlock() }
        return routes
    }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        lock.lock(); routes.append(route); lock.unlock()
        let ok = Data(#"{"error_code":0}"#.utf8)
        if case .subscriberSync = route {
            DispatchQueue.global().asyncAfter(deadline: .now() + syncDelay) { completion(.success(ok)) }
        } else {
            completion(.success(ok))
            if case .updateSubscriberStatus = route { onUpdateStatus?() }
        }
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func cancel() {}
}

private final class SequencedSyncRouter: NetworkRouterType {
    private let lock = NSLock()
    private var pendingSyncDelays: [TimeInterval]
    private var pendingUpdateDelays: [TimeInterval]
    private var sentStatuses: [Int?] = []
    private var landedStatuses: [Int?] = []
    var onUpdateStatus: (() -> Void)?

    init(syncDelays: [TimeInterval], updateDelays: [TimeInterval] = []) {
        pendingSyncDelays = syncDelays
        pendingUpdateDelays = updateDelays
    }

    var statusesSent: [Int?] {
        lock.lock(); defer { lock.unlock() }
        return sentStatuses
    }

    var statusesLanded: [Int?] {
        lock.lock(); defer { lock.unlock() }
        return landedStatuses
    }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        let ok = Data(#"{"error_code":0}"#.utf8)
        switch route {
        case .subscriberSync:
            lock.lock()
            let delay = pendingSyncDelays.isEmpty ? 0 : pendingSyncDelays.removeFirst()
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { completion(.success(ok)) }
        case .updateSubscriberStatus(let body):
            lock.lock()
            sentStatuses.append(body.isUnSubscribed)
            let delay = pendingUpdateDelays.isEmpty ? 0 : pendingUpdateDelays.removeFirst()
            lock.unlock()
            let land = { [weak self] in
                guard let self = self else { return }
                self.lock.lock(); self.landedStatuses.append(body.isUnSubscribed); self.lock.unlock()
                completion(.success(ok))
                self.onUpdateStatus?()
            }
            if delay == 0 { land() } else { DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: land) }
        default:
            completion(.success(ok))
        }
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func cancel() {}
}

final class PermissionChangeOrderingTests: XCTestCase {

    private func makeSUT(syncDelays: [TimeInterval],
                         updateDelays: [TimeInterval] = []) -> (SubscriberServiceManager, SequencedSyncRouter) {
        let router = SequencedSyncRouter(syncDelays: syncDelays, updateDelays: updateDelays)
        let userDefaults = MockUserDefaultsService()
        userDefaults.subscriberHash = "hash-1"
        userDefaults.siteKey = "site-key"
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let sut = SubscriberServiceManager(datasourceProtocol: datasource,
                                           networkRouter: router,
                                           userDefault: userDefaults)
        return (sut, router)
    }

    func test_overlappingChanges_staleStatusIsNeverSentLast() {
        let (sut, router) = makeSUT(syncDelays: [0.6, 0.1])
        let firstUpdate = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { firstUpdate.signal() }

        sut.updateSettingPermission(status: .denied)
        sut.updateSettingPermission(status: .granted)

        XCTAssertEqual(firstUpdate.wait(timeout: .now() + 10), .success)
        Thread.sleep(forTimeInterval: 1.0)

        XCTAssertEqual(router.statusesSent, [0], "only the newest permission status may reach the server")
    }

    func test_overlappingChanges_newestStatusIsSentEvenWhenItsSyncIsSlowest() {
        let (sut, router) = makeSUT(syncDelays: [0.1, 0.6])
        let firstUpdate = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { firstUpdate.signal() }

        sut.updateSettingPermission(status: .granted)
        sut.updateSettingPermission(status: .denied)

        XCTAssertEqual(firstUpdate.wait(timeout: .now() + 10), .success)
        Thread.sleep(forTimeInterval: 0.3)

        XCTAssertEqual(router.statusesSent, [1])
    }

    func test_newerChangeWhileAnOlderWriteIsInFlight_endsWithTheNewerStatusOnTheServer() {
        let (sut, router) = makeSUT(syncDelays: [0.05, 0.05], updateDelays: [0.8, 0.05])

        sut.updateSettingPermission(status: .denied)
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(router.statusesSent, [1], "precondition: the older write is in flight")
        sut.updateSettingPermission(status: .granted)

        let deadline = Date().addingTimeInterval(5)
        while router.statusesLanded.count < 2, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        Thread.sleep(forTimeInterval: 0.3)

        XCTAssertEqual(router.statusesLanded.last, 0, "the server must end on the newest permission status")
        XCTAssertEqual(router.statusesLanded, [1, 0])
    }

    func test_separateChanges_bothStatusesAreSentInOrder() {
        let (sut, router) = makeSUT(syncDelays: [0.1, 0.1])
        let updated = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { updated.signal() }

        sut.updateSettingPermission(status: .denied)
        XCTAssertEqual(updated.wait(timeout: .now() + 10), .success)
        sut.updateSettingPermission(status: .granted)
        XCTAssertEqual(updated.wait(timeout: .now() + 10), .success)

        XCTAssertEqual(router.statusesSent, [1, 0])
    }
}

final class PermissionChangeNonBlockingTests: XCTestCase {

    private func makeSUT(syncDelay: TimeInterval) -> (SubscriberServiceManager, DelayedSyncRouter, MockUserDefaultsService) {
        let router = DelayedSyncRouter(syncDelay: syncDelay)
        let userDefaults = MockUserDefaultsService()
        userDefaults.subscriberHash = "hash-1"
        userDefaults.siteKey = "site-key"
        let datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        let sut = SubscriberServiceManager(datasourceProtocol: datasource,
                                           networkRouter: router,
                                           userDefault: userDefaults)
        return (sut, router, userDefaults)
    }

    func test_updateSettingPermission_onMainThread_returnsWithoutWaitingForSync() {
        let (sut, router, _) = makeSUT(syncDelay: 2)
        let updated = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { updated.signal() }

        let start = CFAbsoluteTimeGetCurrent()
        sut.updateSettingPermission(status: .granted)
        let blocked = CFAbsoluteTimeGetCurrent() - start

        XCTAssertTrue(Thread.isMainThread)
        XCTAssertLessThan(blocked, 0.5)
        XCTAssertEqual(updated.wait(timeout: .now() + 10), .success)
    }

    func test_updateSettingPermission_sendsSyncThenStatusUpdate() {
        let (sut, router, _) = makeSUT(syncDelay: 0.2)
        let updated = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { updated.signal() }

        sut.updateSettingPermission(status: .denied)
        XCTAssertEqual(updated.wait(timeout: .now() + 10), .success)

        let routes = router.requestedRoutes
        XCTAssertEqual(routes.count, 2)
        if case .subscriberSync = routes.first {} else { XCTFail("First request must be the site sync") }
        if case .updateSubscriberStatus = routes.last {} else { XCTFail("Second request must be the status update") }
    }

    func test_updateSettingPermission_deniedWithDeleteOnDisable_marksSubscriberDeleted() {
        let (sut, router, userDefaults) = makeSUT(syncDelay: 0.2)
        userDefaults.notificationPermissionState = .denied
        userDefaults._setIsDeleteSubscriberOnDisable(true)
        let updated = DispatchSemaphore(value: 0)
        router.onUpdateStatus = { updated.signal() }

        sut.updateSettingPermission(status: .denied)
        XCTAssertEqual(updated.wait(timeout: .now() + 10), .success)

        XCTAssertTrue(userDefaults.isSubscriberDeleted)
    }
}
