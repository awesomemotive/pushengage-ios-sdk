import XCTest
import UIKit
import UserNotifications
@testable import PushEngageExtension

private final class ImmediateDownloadRouter: NetworkRouterType {
    private let file: URL
    private let response: URLResponse

    init(file: URL, response: URLResponse) {
        self.file = file
        self.response = response
    }

    func request(_ route: PERouter, completion: @escaping NetworkRouterCompletion) {
        completion(.failure(.networkNotReachable))
    }

    func requestDownload(_ route: PERouter, completion: @escaping NetworkRouterDownloadCompletion) {
        completion(.success((file, response)))
    }

    func cancel() {}
}

final class AttachmentFileTypeTests: XCTestCase {

    private func downloadedPNG() throws -> URL {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try XCTUnwrap(image.pngData()).write(to: url)
        return url
    }

    private func attach(imageURL: String, mimeType: String?) throws -> UNMutableNotificationContent {
        let response = HTTPURLResponse(url: URL(string: imageURL)!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: mimeType.map { ["Content-Type": $0] })!
        let content = UNMutableNotificationContent()
        let operation = DownloadAttachmentOperation(inputValue: (attachmentString: imageURL,
                                                                 contentToModifiy: content,
                                                                 networkService: ImmediateDownloadRouter(file: try downloadedPNG(),
                                                                                                         response: response)))
        let queue = OperationQueue()
        queue.addOperations([operation], waitUntilFinished: true)
        return content
    }

    func test_imageWhoseURLHasNoCleanExtension_isAttachedUsingItsContentType() throws {
        let content = try attach(imageURL: "https://dummyimage.com/360x180/4b5bdc/ffffff.png&text=QA+iOS120",
                                 mimeType: "image/png")
        XCTAssertEqual(content.attachments.count, 1, "the image was dropped because of its file name")
    }

    func test_imageWithoutAnyExtension_isAttachedUsingItsContentType() throws {
        let content = try attach(imageURL: "https://cdn.example.test/images/12345", mimeType: "image/jpeg")
        XCTAssertEqual(content.attachments.count, 1)
    }

    func test_imageWithACleanExtension_isStillAttached() throws {
        let content = try attach(imageURL: "https://cdn.example.test/banner.png", mimeType: "image/png")
        XCTAssertEqual(content.attachments.count, 1)
    }

    func test_cleanExtensionWithAGenericContentType_isStillAttached() throws {
        let content = try attach(imageURL: "https://cdn.example.test/banner.png", mimeType: "application/octet-stream")
        XCTAssertEqual(content.attachments.count, 1, "a generic content type must not override a usable file name")
    }

    func test_cleanExtensionWithoutAContentType_isStillAttached() throws {
        let content = try attach(imageURL: "https://cdn.example.test/banner.png", mimeType: nil)
        XCTAssertEqual(content.attachments.count, 1)
    }

    func test_attachmentTypeHint_onlyForMediaTheSystemCanAttach() {
        func hint(_ mime: String?) -> String? {
            let response = URLResponse(url: URL(string: "https://x.test/a")!, mimeType: mime,
                                       expectedContentLength: 0, textEncodingName: nil)
            return DownloadAttachmentOperation.attachmentOptions(for: response)?[UNNotificationAttachmentOptionsTypeHintKey] as? String
        }
        XCTAssertEqual(hint("image/png"), "public.png")
        XCTAssertEqual(hint("image/jpeg"), "public.jpeg")
        XCTAssertEqual(hint("image/gif"), "com.compuserve.gif")
        XCTAssertNotNil(hint("video/mp4"))
        XCTAssertNotNil(hint("audio/mpeg"))
        XCTAssertNil(hint("application/octet-stream"))
        XCTAssertNil(hint("text/html"))
        XCTAssertNil(hint(nil))
    }
}
