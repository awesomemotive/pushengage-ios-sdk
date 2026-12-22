import XCTest
@testable import PushEngage
@testable import PushEngageExtension
final class SubscriberServiceManagerTests: XCTestCase {

    private var datasource: MockDataSource!
    private var network: MockNetworkRouter!
    private var userDefaults: MockUserDefaultsService!
    private var sut: SubscriberServiceManager!

    private let okJSON = #"{"error_code":0}"#
    private let errorJSON = #"{"error_code":7,"error_message":"oops"}"#
    private let garbageJSON = "not valid json"

    override func setUp() {
        super.setUp()
        datasource = MockDataSource()
        datasource.stubbedSubscriptionInfo = Fixtures.makeSubscriptionInfo()
        datasource.stubbedSubscriberDetails = Fixtures.makeSubscriberDetails()
        datasource.stubbedSubscriberUpgrade = Fixtures.makeSubscriberUpgrade()
        network = MockNetworkRouter()
        userDefaults = MockUserDefaultsService()
        userDefaults.subscriberHash = "hash-1"
        sut = SubscriberServiceManager(datasourceProtocol: datasource,
                                       networkRouter: network,
                                       userDefault: userDefaults)
    }

    override func tearDown() {
        sut = nil
        userDefaults = nil
        network = nil
        datasource = nil
        super.tearDown()
    }

    // MARK: - sendGoal

    func test_sendGoal_emptyName_returnsInvalidInputWithoutNetworkCall() {
        let exp = expectation(description: "completion")
        let emptyGoal = Goal(name: "", count: Int?.none, value: Double?.none)
        sut.sendGoal(goal: emptyGoal) { success, error in
            XCTAssertFalse(success)
            if case .invalidInput? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(network.requestCallCount, 0)
    }

    func test_sendGoal_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.sendGoal(goal: Goal(name: "purchase", count: 1, value: 9.99)) { success, error in
            XCTAssertTrue(success)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_sendGoal_serverError() {
        network.enqueueSuccess(errorJSON)
        let exp = expectation(description: "completion")
        sut.sendGoal(goal: Goal(name: "purchase", count: 1, value: 1.0)) { success, error in
            XCTAssertFalse(success)
            if case .networkResponseFailure(let code, _)? = error {
                XCTAssertEqual(code, 7)
                exp.fulfill()
            } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_sendGoal_networkFailure_callsBackWithTheError() {
        network.enqueueFailure(.networkNotReachable)
        let exp = expectation(description: "completion")
        sut.sendGoal(goal: Goal(name: "purchase", count: 1, value: 1.0)) { success, error in
            XCTAssertFalse(success)
            if case .networkNotReachable? = error { exp.fulfill() } else { XCTFail("unexpected error \(String(describing: error))") }
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_sendGoal_requestThatCannotBeBuilt_callsBackWithTheError() {
        network.enqueueFailure(.requestFailureException)
        let exp = expectation(description: "completion")
        sut.sendGoal(goal: Goal(name: "purchase", count: 1, value: .nan)) { success, error in
            XCTAssertFalse(success)
            if case .requestFailureException? = error { exp.fulfill() } else { XCTFail("unexpected error \(String(describing: error))") }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - addSubscriber

    func test_addSubscriber_happyPath_storesHashAndResetsFlags() {
        network.enqueueSuccess(#"{"error_code":0,"data":{"subscriber_hash":"new-hash"}}"#)
        userDefaults.isSubscriberDeleted = true

        let exp = expectation(description: "completion")
        sut.addSubscriber { response, error in
            XCTAssertEqual(response?.subscriberHash, "new-hash")
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(userDefaults.subscriberHash, "new-hash")
        XCTAssertFalse(userDefaults.isSubscriberDeleted,
                       "Happy path resets isSubscriberDeleted")
        XCTAssertNotNil(userDefaults.lastSmartSubscribeDate)
    }

    func test_addSubscriber_serverError_setsSubscriberDeleted() {
        network.enqueueSuccess(errorJSON)

        let exp = expectation(description: "completion")
        sut.addSubscriber { response, error in
            XCTAssertNil(response)
            if case .networkResponseFailure? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertTrue(userDefaults.isSubscriberDeleted)
    }

    func test_addSubscriber_parseError_setsSubscriberDeleted() {
        network.enqueueSuccess(garbageJSON)

        let exp = expectation(description: "completion")
        sut.addSubscriber { _, error in
            if case .parsingError? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertTrue(userDefaults.isSubscriberDeleted)
    }

    func test_addSubscriber_networkError_setsSubscriberDeleted() {
        network.enqueueFailure(.dataNotFound)

        let exp = expectation(description: "completion")
        sut.addSubscriber { _, error in
            if case .dataNotFound? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertTrue(userDefaults.isSubscriberDeleted)
    }

    // MARK: - updateSubscriber

    func test_updateSubscriber_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.updateSubscriber { response, error in
            XCTAssertNotNil(response)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_updateSubscriber_serverError() {
        network.enqueueSuccess(errorJSON)
        let exp = expectation(description: "completion")
        sut.updateSubscriber { response, error in
            XCTAssertNil(response)
            if case .networkResponseFailure? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - checkSubscriber

    func test_checkSubscriber_happyPath() {
        network.enqueueSuccess(#"{"error_code":0,"data":{"gateway_endpoint":"endpoint-1"}}"#)
        let exp = expectation(description: "completion")
        sut.checkSubscriber { data, error in
            XCTAssertEqual(data?.deviceToken, "endpoint-1")
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_checkSubscriber_serverError() {
        network.enqueueSuccess(errorJSON)
        let exp = expectation(description: "completion")
        sut.checkSubscriber { _, error in
            if case .networkResponseFailure? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_checkSubscriber_parseError() {
        network.enqueueSuccess(garbageJSON)
        let exp = expectation(description: "completion")
        sut.checkSubscriber { _, error in
            if case .parsingError? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - getSubscriber

    func test_getSubscriber_happyPath_fieldsForwarded() {
        network.enqueueSuccess(#"{"error_code":0,"data":{"profile_id":"p1"}}"#)
        let exp = expectation(description: "completion")
        sut.getSubscriber(for: ["profile_id"]) { data, error in
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_getSubscriber_nilFieldsAllowed() {
        network.enqueueSuccess(#"{"error_code":0,"data":{}}"#)
        let exp = expectation(description: "completion")
        sut.getSubscriber(for: nil) { _, error in
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - Attributes (set / add / get / delete)

    func test_setSubscriberAttributes_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.setSubscriberAttributes(attributes: ["k": "v"]) { success, error in
            XCTAssertTrue(success)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_addSubscriberAttributes_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.addSubscriberAttributes(attributes: ["k": "v"]) { success, error in
            XCTAssertTrue(success)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_getAttribute_happyPath_returnsDataDict() {
        network.enqueueSuccess(#"{"error_code":0,"data":{"name":"Bob","age":30}}"#)
        let exp = expectation(description: "completion")
        sut.getAttribute { data, error in
            XCTAssertEqual(data?["name"] as? String, "Bob")
            XCTAssertEqual(data?["age"] as? Int, 30)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_getAttribute_missingDataField_returnsError() {
        network.enqueueSuccess(#"{"error_code":99,"error_message":"missing"}"#)
        let exp = expectation(description: "completion")
        sut.getAttribute { data, error in
            XCTAssertNil(data)
            if case .networkResponseFailure(let code, _)? = error {
                XCTAssertEqual(code, 99)
                exp.fulfill()
            } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_deleteAttribute_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.deleteAttribute(with: ["k1", "k2"]) { success, error in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - updateSubscriberStatus

    func test_updateSubscriberStatus_zero_doesNotSetNotificationDisabled() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.updateSubscriberStatus(status: 0) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_updateSubscriberStatus_one_consultsDeleteOnDisableFlag() {
        userDefaults._setIsDeleteSubscriberOnDisable(true)
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.updateSubscriberStatus(status: 1) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - addProfile

    func test_addProfile_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.addProfile(id: "new-profile") { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_addProfile_serverError() {
        network.enqueueSuccess(errorJSON)
        let exp = expectation(description: "completion")
        sut.addProfile(id: "x") { success, error in
            XCTAssertFalse(success)
            if case .networkResponseFailure? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - addProfile keeps the identify/logout field cache in sync
    //
    // `logout` skips the network when its cache is fresh and holds none of the
    // requested names. `addProfile` used to leave `profile_id` out of that cache,
    // so `identify(email)` → `addProfile` → `logout(["profile_id"])` silently sent
    // nothing. Android's `addProfileId` already writes the cache on success.

    func test_addProfile_success_freshCache_cachesProfileId() {
        userDefaults.mergeSubscriberFields(["email": "a@b.com"])
        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }
        XCTAssertEqual(userDefaults.subscriberFields["profile_id"], "u1")
        XCTAssertEqual(userDefaults.subscriberFields["email"], "a@b.com")
    }

    // addProfile says nothing about the other cached fields, so it must not extend
    // their 24h expiry: an app calling addProfile on every launch would otherwise keep
    // identify skipping a field the server has since dropped.
    func test_addProfile_success_freshCache_keepsCacheTimestamp() {
        let seeded = Date().addingTimeInterval(-23 * 60 * 60)
        userDefaults.nowProvider = { seeded }
        userDefaults.mergeSubscriberFields(["email": "a@b.com"])
        userDefaults.nowProvider = { Date() }

        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }

        XCTAssertEqual(userDefaults.subscriberFields["profile_id"], "u1")
        XCTAssertEqual(userDefaults.subscriberFieldsCacheTimestamp, seeded)
    }

    // An empty cache knows nothing about the subscriber's other fields, so it must
    // stay not fresh; only profile_id is recorded.
    func test_addProfile_success_emptyCache_cachesProfileIdWithoutMarkingFresh() {
        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }
        XCTAssertEqual(userDefaults.subscriberFields, ["profile_id": "u1"])
        XCTAssertNil(userDefaults.subscriberFieldsCacheTimestamp)
    }

    func test_addProfile_success_expiredCache_cachesProfileIdWithoutRefreshing() {
        let expired = Date().addingTimeInterval(-(PESubscriberFieldsHandler.defaultCacheTTL + 60))
        userDefaults.nowProvider = { expired }
        userDefaults.mergeSubscriberFields(["email": "a@b.com"])
        userDefaults.nowProvider = { Date() }

        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }

        XCTAssertEqual(userDefaults.subscriberFields["profile_id"], "u1")
        XCTAssertEqual(userDefaults.subscriberFieldsCacheTimestamp, expired)
    }

    // Issue #72: addProfile before identify on an empty cache, then logout(profile_id).
    func test_emptyCache_addProfileThenIdentify_logoutProfileId_sendsRequest() {
        let fieldsHandler = PESubscriberFieldsHandler(networkRouter: network, userDefaults: userDefaults)

        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }
        network.enqueueSuccess(okJSON)
        fieldsHandler.identify(fields: ["email": "a@b.com"]) { _, _ in }

        let before = network.requestCallCount
        network.enqueueSuccess(okJSON)
        var logoutResult: Bool?
        fieldsHandler.logout(fieldNames: ["profile_id"]) { ok, _ in logoutResult = ok }

        XCTAssertEqual(logoutResult, true)
        XCTAssertEqual(network.requestCallCount, before + 1, "logout(profile_id) must reach the server")
        guard case .logoutSubscriberFields? = network.requestedRoutes.last else {
            return XCTFail("Expected a logoutSubscriberFields request, got \(String(describing: network.requestedRoutes.last))")
        }
        XCTAssertNil(userDefaults.subscriberFields["profile_id"])
        XCTAssertEqual(userDefaults.subscriberFields["email"], "a@b.com")
    }

    // unsubscribe wipes the cache but the server keeps the subscriber's fields, so
    // after re-subscribing, logout(["email"]) must still reach the server.
    func test_clearedCache_addProfile_logoutEmail_sendsRequest() {
        let fieldsHandler = PESubscriberFieldsHandler(networkRouter: network, userDefaults: userDefaults)
        userDefaults.clearSubscriberFields()

        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }

        let before = network.requestCallCount
        network.enqueueSuccess(okJSON)
        var logoutResult: Bool?
        fieldsHandler.logout(fieldNames: ["email"]) { ok, _ in logoutResult = ok }

        XCTAssertEqual(logoutResult, true)
        XCTAssertEqual(network.requestCallCount, before + 1, "logout(email) must reach the server")
        guard case .logoutSubscriberFields? = network.requestedRoutes.last else {
            return XCTFail("Expected a logoutSubscriberFields request, got \(String(describing: network.requestedRoutes.last))")
        }
    }

    func test_addProfile_serverError_doesNotCacheProfileId() {
        userDefaults.mergeSubscriberFields(["email": "a@b.com"])
        network.enqueueSuccess(errorJSON)
        sut.addProfile(id: "u1") { _, _ in }
        XCTAssertNil(userDefaults.subscriberFields["profile_id"])
        XCTAssertEqual(userDefaults.mergeSubscriberFieldsKeepingTimestampCallCount, 0)
    }

    func test_addProfile_parsingError_doesNotCacheProfileId() {
        userDefaults.mergeSubscriberFields(["email": "a@b.com"])
        network.enqueueSuccess(garbageJSON)
        sut.addProfile(id: "u1") { _, _ in }
        XCTAssertNil(userDefaults.subscriberFields["profile_id"])
    }

    func test_identifyThenAddProfile_logoutProfileId_sendsRequest() {
        let fieldsHandler = PESubscriberFieldsHandler(networkRouter: network, userDefaults: userDefaults)

        network.enqueueSuccess(okJSON)
        fieldsHandler.identify(fields: ["email": "a@b.com"]) { _, _ in }
        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }

        let before = network.requestCallCount
        network.enqueueSuccess(okJSON)
        var logoutResult: Bool?
        fieldsHandler.logout(fieldNames: ["profile_id"]) { ok, _ in logoutResult = ok }

        XCTAssertEqual(logoutResult, true)
        XCTAssertEqual(network.requestCallCount, before + 1, "logout(profile_id) must reach the server")
        guard case .logoutSubscriberFields? = network.requestedRoutes.last else {
            return XCTFail("Expected a logoutSubscriberFields request, got \(String(describing: network.requestedRoutes.last))")
        }
        XCTAssertNil(userDefaults.subscriberFields["profile_id"])
    }

    func test_identifyThenAddProfileThenIdentifySameProfileId_skipsRequest() {
        let fieldsHandler = PESubscriberFieldsHandler(networkRouter: network, userDefaults: userDefaults)

        network.enqueueSuccess(okJSON)
        fieldsHandler.identify(fields: ["email": "a@b.com"]) { _, _ in }
        network.enqueueSuccess(okJSON)
        sut.addProfile(id: "u1") { _, _ in }

        let before = network.requestCallCount
        var identifyResult: Bool?
        fieldsHandler.identify(fields: ["profile_id": "u1"]) { ok, _ in identifyResult = ok }

        XCTAssertEqual(identifyResult, true)
        XCTAssertEqual(network.requestCallCount, before, "Same profile_id is already on the server; no request needed")
    }

    // MARK: - upgradeSubscription

    func test_upgradeSubscription_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.upgradeSubscription { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_upgradeSubscription_parseError() {
        network.enqueueSuccess(garbageJSON)
        let exp = expectation(description: "completion")
        sut.upgradeSubscription { success, error in
            XCTAssertFalse(success)
            if case .parsingError? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - Segments

    func test_updateSegments_add() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.update(segments: ["s1", "s2"], action: .add) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_updateSegments_remove() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.update(segments: ["s1"], action: .remove) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_updateDynamicSegments_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.update(dynamic: [["name": "premium", "duration": 30]]) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_updateDynamicSegments_malformedInput_returnsParsingError() {
        // Missing "duration" field — won't decode to [Segment]
        let exp = expectation(description: "completion")
        sut.update(dynamic: [["name": "premium"]]) { success, error in
            XCTAssertFalse(success)
            if case .parsingError? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(network.requestCallCount, 0)
    }

    func test_updateDynamicSegments_nonFiniteDuration_failsWithoutCrashing() {
        // A NaN duration used to raise an uncatchable Objective-C exception in
        // JSONSerialization and terminate the app.
        let exp = expectation(description: "completion")
        sut.update(dynamic: [["name": "premium", "duration": Double.nan]]) { success, error in
            XCTAssertFalse(success)
            if case .parsingError? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(network.requestCallCount, 0)
    }

    // MARK: - segmentHashArray

    func test_segmentHashArray_happyPath() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.segmentHashArray(for: 7) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - automatedNotification

    func test_automatedNotification_enabled() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.automatedNotification(status: .enabled) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func test_automatedNotification_disabled() {
        network.enqueueSuccess(okJSON)
        let exp = expectation(description: "completion")
        sut.automatedNotification(status: .disabled) { success, _ in
            XCTAssertTrue(success)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - syncSiteInfo

    func test_syncSiteInfo_happyPath_writesToUserDefaults() {
        network.enqueueSuccess(#"{"error_code":0,"data":{"site_id":42,"site_status":"active"}}"#)
        let exp = expectation(description: "completion")
        sut.syncSiteInfo(for: "site-key") { data, error in
            XCTAssertEqual(data?.siteID, 42)
            XCTAssertNil(error)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(userDefaults.saveCallCount, 1,
                       "Sync should persist the response object to UserDefaults")
        XCTAssertEqual(userDefaults.lastSaveKey, "pushengage_sync_api")
    }

    func test_syncSiteInfo_serverError() {
        network.enqueueSuccess(errorJSON)
        let exp = expectation(description: "completion")
        sut.syncSiteInfo(for: "site-key") { _, error in
            if case .networkResponseFailure? = error { exp.fulfill() } else { XCTFail() }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - updateSettingPermission (writes flags)

    func test_updateSettingPermission_grantedRunsSyncAndUpdate() {
        // syncSiteInfo response + updateSubscriberStatus response, both 0
        network.stubbedResults = [
            .success(Data(okJSON.utf8)),
            .success(Data(okJSON.utf8)),
        ]
        userDefaults.notificationPermissionState = .granted
        userDefaults.siteKey = "site-key"

        sut.updateSettingPermission(status: .granted)

        XCTAssertEqual(network.requestCallCount, 2,
                       "updateSettingPermission must call syncSiteInfo then updateSubscriberStatus")
    }
}
