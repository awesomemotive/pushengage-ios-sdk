import XCTest
import CoreData
import WebKit
@testable import PushEngage

private final class SilentServer {
    private let socketFD: Int32
    let port: UInt16

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "SilentServer", code: 1) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            throw NSError(domain: "SilentServer", code: 2)
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        socketFD = fd
        port = UInt16(bigEndian: address.sin_port)
    }

    deinit { close(socketFD) }
}

private final class MainFrameCapture: NSObject, WKNavigationDelegate {
    var frame: WKFrameInfo?
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if frame == nil { frame = navigationAction.targetFrame }
        decisionHandler(.allow)
    }

    static let shared: WKFrameInfo = {
        let capture = MainFrameCapture()
        let webView = WKWebView()
        webView.navigationDelegate = capture
        webView.loadHTMLString("<p>x</p>", baseURL: nil)
        let deadline = Date().addingTimeInterval(10)
        while capture.frame == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return capture.frame!
    }()
}

private final class StubScriptMessage: WKScriptMessage {
    private let stubBody: Any
    init(body: Any) {
        stubBody = body
        super.init()
    }
    override var body: Any { stubBody }
    override var name: String { "pushengageHandler" }
    override var frameInfo: WKFrameInfo { MainFrameCapture.shared }
}

private final class DismissCounter: IAMViewControllerDelegate {
    var dismissals = 0
    func messageDidDismiss() { dismissals += 1 }
    func handleCustomAction(actionId: String, parameters: [String: String]) {}
}

final class IAMRevealTimeoutTests: XCTestCase {
    private var containers: [NSPersistentContainer] = []
    private var window: UIWindow?
    private var server: SilentServer!
    private var counter: DismissCounter!

    override func setUpWithError() throws {
        try super.setUpWithError()
        _ = MainFrameCapture.shared
        server = try SilentServer()
        counter = DismissCounter()
    }

    override func tearDown() {
        window?.isHidden = true
        window = nil
        containers.removeAll()
        server = nil
        counter = nil
        super.tearDown()
    }

    private func makeController(revealTimeout: TimeInterval, displayDuration: Int64) -> IAMViewController {
        let container = NSPersistentContainer(name: "InAppMessaging",
                                              managedObjectModel: IAMCoreDataManager.managedObjectModel!)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
        containers.append(container)

        let message = IAMMessage(context: container.viewContext)
        message.id = "reveal-\(UUID().uuidString)"
        message.position = IAMPosition.center.rawValue
        message.htmlContent = "<html><body><p>Hello</p>"
            + "<img src=\"https://127.0.0.1:\(server.port)/never.png\"></body></html>"
        message.displayDuration = displayDuration
        message.shouldDismissOnTap = false

        let controller = IAMViewController(message: message, revealTimeout: revealTimeout)
        controller.delegate = counter
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        return controller
    }

    private func container(of controller: IAMViewController) throws -> UIView {
        func find(_ view: UIView) -> WKWebView? {
            if let webView = view as? WKWebView { return webView }
            for subview in view.subviews { if let found = find(subview) { return found } }
            return nil
        }
        return try XCTUnwrap(find(controller.view)?.superview)
    }

    private func postHeight(_ height: Double, to controller: IAMViewController) {
        controller.userContentController(WKUserContentController(),
                                         didReceive: StubScriptMessage(body: ["id": "contentHeight",
                                                                              "height": NSNumber(value: height)]))
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func spin(upTo seconds: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    func test_defaultRevealTimeout_matchesAndroid() {
        XCTAssertEqual(IAMViewController.defaultRevealTimeout, 0.8)
    }

    func test_pageThatNeverFinishesLoading_isRevealedAfterTheTimeout() throws {
        let controller = makeController(revealTimeout: 0.3, displayDuration: 0)
        let card = try container(of: controller)
        XCTAssertEqual(card.alpha, 0)

        spin(upTo: 3) { card.alpha == 1 }

        XCTAssertEqual(card.alpha, 1, "a hanging subresource must not keep the message invisible")
    }

    private func cardHeight(_ card: UIView) -> CGFloat? {
        card.constraints.first {
            $0.firstItem === card && $0.firstAttribute == .height && $0.secondItem == nil && $0.isActive
        }?.constant
    }

    func test_timeoutBeforeThePageLoads_stillEndsAtTheContentHeight() throws {
        let controller = makeController(revealTimeout: 0.01, displayDuration: 0)
        let card = try container(of: controller)

        spin(upTo: 3) { card.alpha == 1 }
        spin(2)

        XCTAssertEqual(card.alpha, 1)
        let height = try XCTUnwrap(cardHeight(card))
        XCTAssertGreaterThan(height, 10, "the card was sized from the empty document before the page loaded")
        XCTAssertNotEqual(height, 350, "the card kept its placeholder height")
    }

    func test_dismissTimer_doesNotRunWhileTheMessageIsHidden() throws {
        let controller = makeController(revealTimeout: 60, displayDuration: 1)
        let card = try container(of: controller)

        spin(1.6)

        XCTAssertEqual(card.alpha, 0, "precondition: nothing has revealed the message yet")
        XCTAssertEqual(counter.dismissals, 0, "the display duration was used up before the message appeared")

        postHeight(120, to: controller)
        XCTAssertEqual(card.alpha, 1)
        spin(upTo: 3) { counter.dismissals > 0 }

        XCTAssertEqual(counter.dismissals, 1, "the display duration starts once the message is visible")
    }

    func test_dismissTimer_startsOnTimeoutReveal() throws {
        let controller = makeController(revealTimeout: 0.3, displayDuration: 1)
        let card = try container(of: controller)

        spin(1.1)
        XCTAssertEqual(card.alpha, 1)
        XCTAssertEqual(counter.dismissals, 0, "display duration counted from load start, not from reveal")

        spin(upTo: 3) { counter.dismissals > 0 }
        XCTAssertEqual(counter.dismissals, 1)
    }

    func test_laterHeightReports_doNotRestartTheDismissTimer() throws {
        let controller = makeController(revealTimeout: 0.3, displayDuration: 1)
        let card = try container(of: controller)

        postHeight(120, to: controller)
        XCTAssertEqual(card.alpha, 1)
        spin(0.5)
        postHeight(160, to: controller)
        spin(0.8)

        XCTAssertEqual(counter.dismissals, 1, "the dismiss timer must run from the first reveal only")

        postHeight(200, to: controller)
        spin(1.5)
        XCTAssertEqual(counter.dismissals, 1, "a height report after dismissal must not schedule another dismissal")
    }

    func test_heightReportAfterClosing_neitherRevealsNorSchedulesADismissal() throws {
        let controller = makeController(revealTimeout: 60, displayDuration: 1)
        let card = try container(of: controller)

        controller.beginAppearanceTransition(false, animated: false)
        controller.endAppearanceTransition()
        postHeight(120, to: controller)
        spin(1.5)

        XCTAssertEqual(card.alpha, 0, "a closing message faded back in")
        XCTAssertEqual(counter.dismissals, 0, "a closing message scheduled its own dismissal")
    }

    func test_zeroDisplayDuration_neverAutoDismisses() throws {
        let controller = makeController(revealTimeout: 0.3, displayDuration: 0)
        let card = try container(of: controller)

        spin(1.5)

        XCTAssertEqual(card.alpha, 1)
        XCTAssertEqual(counter.dismissals, 0)
    }
}
