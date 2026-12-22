import XCTest
import UIKit
import UserNotifications
@testable import PushEngage
@testable import PushEngageExtension

final class AttachmentOperationCompletionTests: XCTestCase {

    private func returnsWithin(_ seconds: TimeInterval, _ work: @escaping () -> Void) -> Bool {
        let done = expectation(description: "returned")
        Thread {
            work()
            done.fulfill()
        }.start()
        return XCTWaiter().wait(for: [done], timeout: seconds) == .completed
    }

    private func pngFile() throws -> URL {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try XCTUnwrap(image.pngData()).write(to: url)
        return url
    }

    func test_nonHttpsAttachment_operationFinishesAndWaitReturns() {
        let content = UNMutableNotificationContent()
        let network = MockNetworkRouter()
        let operation = DownloadAttachmentOperation(inputValue: (attachmentString: "http://example.test/img.png",
                                                                 contentToModifiy: content,
                                                                 networkService: network))
        XCTAssertTrue(returnsWithin(3) { OperationQueue().addOperations([operation], waitUntilFinished: true) })
        XCTAssertTrue(operation.isFinished)
        XCTAssertFalse(operation.isExecuting)
        XCTAssertEqual(network.downloadCallCount, 0)
        XCTAssertTrue(content.attachments.isEmpty)
    }

    func test_missingAttachment_operationFinishesAndWaitReturns() {
        let operation = DownloadAttachmentOperation(inputValue: nil)
        XCTAssertTrue(returnsWithin(3) { OperationQueue().addOperations([operation], waitUntilFinished: true) })
        XCTAssertTrue(operation.isFinished)
        if case .failure(.cancelled) = operation.result {} else {
            XCTFail("Expected a cancelled result, got \(String(describing: operation.result))")
        }
    }

    func test_httpsAttachment_isStillDownloadedAndAttached() throws {
        let content = UNMutableNotificationContent()
        let network = MockNetworkRouter()
        let response = URLResponse(url: URL(string: "https://example.test/img.png")!,
                                   mimeType: "image/png", expectedContentLength: 0, textEncodingName: nil)
        network.stubbedDownloadResults = [.success((try pngFile(), response))]
        let operation = DownloadAttachmentOperation(inputValue: (attachmentString: "https://example.test/img.png",
                                                                 contentToModifiy: content,
                                                                 networkService: network))
        XCTAssertTrue(returnsWithin(3) { OperationQueue().addOperations([operation], waitUntilFinished: true) })
        XCTAssertEqual(network.downloadCallCount, 1)
        XCTAssertEqual(content.attachments.count, 1)
    }

    private func runSponsoredChain(_ result: Result<SponsoredData, PEError>) -> Bool {
        let lifecycle = MockNotificationLifeCycleService()
        lifecycle.sponseredResult = result
        let content = UNMutableNotificationContent()
        content.userInfo = ["pe": ["tag": "sponsored", "rf": 1]]
        let input: SponseredNotificationInput = (nil, content, lifecycle, MockNetworkRouter(),
                                                 PENotification(userInfo: content.userInfo))
        let sponsor = SponseredNotifictaionOperation(input: input)
        let download = DownloadAttachmentOperation(inputValue: nil)
        download.addDependency(sponsor)
        return returnsWithin(3) { OperationQueue().addOperations([sponsor, download], waitUntilFinished: true) }
    }

    func test_sponsoredChain_fetchSuccessWithoutIcon_returns() throws {
        let json = #"{"t":"Sponsored Title","b":"Sponsored Body","tag":"sp-tag","u":"https://example.test/sp"}"#
        let data = try JSONDecoder().decode(SponsoredData.self, from: Data(json.utf8))
        XCTAssertTrue(runSponsoredChain(.success(data)))
    }

    func test_sponsoredChain_fetchFailure_returns() {
        XCTAssertTrue(runSponsoredChain(.failure(.networkError)))
    }

    func test_appCustomAlertPush_withNonHttpsAttachment_createsRequestWithoutAttachment() {
        let notification = PENotification(userInfo: [
            "aps": ["content-available": 1],
            "pe": ["tag": "custom-alert", "t": "Title", "b": "Body", "att": "http://example.test/img.png"]
        ])
        var request: UNNotificationRequest?
        XCTAssertTrue(returnsWithin(3) {
            request = Utility.createUNNotificationRequest(notification: notification, networkService: MockNetworkRouter())
        })
        XCTAssertEqual(request?.content.title, "Title")
        XCTAssertEqual(request?.content.attachments.count, 0)
    }

    func test_extension_withNonHttpsAttachment_returnsAndTracksView() {
        let lifecycle = MockNotificationLifeCycleService()
        let userDefaults = MockUserDefaultsService()
        userDefaults.subscriberHash = "hash-1"
        let sut = NotificationExtensionManager(networkService: MockNetworkRouter(),
                                               notifcationLifeCycleService: lifecycle,
                                               userDefaultDatasource: userDefaults)
        let content = UNMutableNotificationContent()
        content.userInfo = [
            "aps": ["alert": ["title": "A", "body": "B"], "mutable-content": 1],
            "pe": ["tag": "nse-tag", "att": "http://example.test/img.png"]
        ]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        XCTAssertTrue(returnsWithin(3) { sut.didReceiveNotificationExtensionRequest(request, bestContentHandler: content) })
        XCTAssertEqual(lifecycle.lifecycleCalls.count, 1)
        XCTAssertEqual(lifecycle.lifecycleCalls.first?.notificationId, "nse-tag")
    }
}
