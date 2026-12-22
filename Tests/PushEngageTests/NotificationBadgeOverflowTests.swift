import XCTest
import UserNotifications
@testable import PushEngage
@testable import PushEngageExtension

final class NotificationBadgeOverflowTests: XCTestCase {

    private var userDefaults: MockUserDefaultsService!
    private var sut: NotificationExtensionManager!

    override func setUp() {
        super.setUp()
        userDefaults = MockUserDefaultsService()
        sut = NotificationExtensionManager(networkService: MockNetworkRouter(),
                                           notifcationLifeCycleService: MockNotificationLifeCycleService(),
                                           userDefaultDatasource: userDefaults)
    }

    override func tearDown() {
        sut = nil
        userDefaults = nil
        super.tearDown()
    }

    @discardableResult
    private func receive(badge: Int? = nil, increment: Int? = nil) -> UNMutableNotificationContent {
        var aps: [String: Any] = ["alert": ["title": "A", "body": "B"]]
        if let badge { aps["badge"] = badge }
        var pe: [String: Any] = ["tag": UUID().uuidString]
        if let increment { pe["bi"] = increment }
        let content = UNMutableNotificationContent()
        content.userInfo = ["aps": aps, "pe": pe]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        sut.didReceiveNotificationExtensionRequest(request, bestContentHandler: content)
        return content
    }

    func test_maxBadgeThenPositiveIncrement_saturatesWithoutCrashing() {
        receive(badge: Int.max)
        let content = receive(increment: 1)
        XCTAssertEqual(userDefaults.badgeCount, Int.max)
        XCTAssertEqual(content.badge?.intValue, Int.max)
    }

    func test_maxIncrementOnPositiveCount_saturatesWithoutCrashing() {
        userDefaults.badgeCount = 3
        receive(increment: Int.max)
        XCTAssertEqual(userDefaults.badgeCount, Int.max)
    }

    func test_minBadgeThenNegativeIncrement_floorsAtZeroWithoutCrashing() {
        receive(badge: Int.min)
        let content = receive(increment: -1)
        XCTAssertEqual(userDefaults.badgeCount, 0)
        XCTAssertEqual(content.badge?.intValue, 0)
    }

    func test_normalIncrement_addsExactly() {
        userDefaults.badgeCount = 2
        let content = receive(increment: 3)
        XCTAssertEqual(userDefaults.badgeCount, 5)
        XCTAssertEqual(content.badge?.intValue, 5)
    }

    func test_negativeIncrementBelowZero_floorsAtZero() {
        userDefaults.badgeCount = 1
        receive(increment: -5)
        XCTAssertEqual(userDefaults.badgeCount, 0)
    }
}
