import XCTest
import UIKit
import UserNotifications
@testable import PushEngage
@testable import PushEngageExtension

private final class HeldDownloadRouter: NetworkRouterType {
    private let lock = NSLock()
    private var heldCompletion: NetworkRouterDownloadCompletion?

    var pendingDownload: NetworkRouterDownloadCompletion? {
        lock.lock(); defer { lock.unlock() }
        return heldCompletion
    }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        lock.lock(); heldCompletion = completion; lock.unlock()
    }

    func cancel() {}
}

private final class IdleResultOperation: AsyncResultOperation<String, PEError>, @unchecked Sendable {
    override func main() {}
}

private final class CancelRacingStartOperation: AsyncResultOperation<String, PEError>, @unchecked Sendable {
    private var cancelledReads = 0
    override var isCancelled: Bool {
        cancelledReads += 1
        return cancelledReads == 1 ? false : super.isCancelled
    }
    override func main() {}
}

final class AsyncResultOperationHardeningTests: XCTestCase {

    func test_cancelLandingJustAfterStartChecksForIt_stillFinishes() {
        let operation = CancelRacingStartOperation()
        operation.cancel(with: .cancelled)
        operation.start()

        XCTAssertTrue(operation.isFinished, "an operation cancelled as it started never finished")
        XCTAssertFalse(operation.isExecuting)
        if case .failure(.cancelled) = operation.result {} else {
            XCTFail("Expected a cancelled result, got \(String(describing: operation.result))")
        }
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

    func test_downloadCompletingAfterCancel_doesNotAttachTheImage() throws {
        let content = UNMutableNotificationContent()
        let router = HeldDownloadRouter()
        let operation = DownloadAttachmentOperation(inputValue: (attachmentString: "https://example.test/img.png",
                                                                 contentToModifiy: content,
                                                                 networkService: router))
        let queue = OperationQueue()
        queue.addOperation(operation)

        let deadline = Date().addingTimeInterval(5)
        while router.pendingDownload == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        let completion = try XCTUnwrap(router.pendingDownload, "the download never started")

        operation.cancel()
        XCTAssertTrue(operation.isFinished)

        let response = URLResponse(url: URL(string: "https://example.test/img.png")!,
                                   mimeType: "image/png", expectedContentLength: 0, textEncodingName: nil)
        completion(.success((try pngFile(), response)))

        XCTAssertTrue(content.attachments.isEmpty, "a cancelled download must not change the notification")
        if case .failure(.cancelled) = operation.result {} else {
            XCTFail("Expected the cancelled result to stand, got \(String(describing: operation.result))")
        }
    }

    func test_concurrentFinishAndCancel_deliverExactlyOneResult() {
        for iteration in 0..<2000 {
            let operation = IdleResultOperation()
            let lock = NSLock()
            var deliveries = 0
            operation.onResult = { _ in
                lock.lock(); deliveries += 1; lock.unlock()
            }
            operation.start()

            DispatchQueue.concurrentPerform(iterations: 2) { index in
                if index == 0 {
                    operation.finish(with: .success("done"))
                } else {
                    operation.cancel(with: .cancelled)
                }
            }

            XCTAssertTrue(operation.isFinished)
            XCTAssertEqual(deliveries, 1, "iteration \(iteration) delivered \(deliveries) results")
            if deliveries != 1 { return }
        }
    }

    func test_finishAfterFinish_keepsTheFirstResult() {
        let operation = IdleResultOperation()
        var deliveries = 0
        operation.onResult = { _ in deliveries += 1 }
        operation.start()

        operation.finish(with: .success("first"))
        operation.finish(with: .success("second"))
        operation.cancel(with: .cancelled)

        XCTAssertEqual(deliveries, 1)
        if case .success("first") = operation.result {} else {
            XCTFail("Expected the first result, got \(String(describing: operation.result))")
        }
    }

    func test_cancelBeforeStart_stillFinishesWhenStarted() {
        let operation = IdleResultOperation()
        operation.cancel(with: .cancelled)
        operation.start()

        XCTAssertTrue(operation.isFinished)
        XCTAssertFalse(operation.isExecuting)
        if case .failure(.cancelled) = operation.result {} else {
            XCTFail("Expected a cancelled result, got \(String(describing: operation.result))")
        }
    }
}
