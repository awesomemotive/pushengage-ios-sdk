import XCTest
import CoreData
import WebKit
@testable import PushEngage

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

final class IAMContentHeightValidationTests: XCTestCase {
    private var containers: [NSPersistentContainer] = []
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        containers.removeAll()
        super.tearDown()
    }

    private func makeController(position: IAMPosition = .center) -> IAMViewController {
        let container = NSPersistentContainer(name: "InAppMessaging",
                                              managedObjectModel: IAMCoreDataManager.managedObjectModel!)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
        containers.append(container)

        let message = IAMMessage(context: container.viewContext)
        message.id = "height-\(UUID().uuidString)"
        message.position = position.rawValue
        message.htmlContent = "<html><body>x</body></html>"
        message.displayDuration = 0
        message.shouldDismissOnTap = false

        let controller = IAMViewController(message: message)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        controller.loadViewIfNeeded()
        controller.view.layoutIfNeeded()
        return controller
    }

    private func postHeight(_ height: Double, to controller: IAMViewController) {
        controller.userContentController(WKUserContentController(),
                                         didReceive: StubScriptMessage(body: ["id": "contentHeight",
                                                                              "height": NSNumber(value: height)]))
    }

    private func heightConstants(in view: UIView) -> [CGFloat] {
        var constants = view.constraints
            .filter { $0.firstAttribute == .height && $0.secondItem == nil && $0.isActive }
            .map(\.constant)
        for subview in view.subviews { constants += heightConstants(in: subview) }
        return constants.sorted()
    }

    private func webView(in view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView { return webView }
        for subview in view.subviews { if let found = webView(in: subview) { return found } }
        return nil
    }

    func test_rejectedHeight_stillRevealsTheMessage() throws {
        for height in [Double.nan, .infinity, -.infinity, -50] {
            let controller = makeController()
            let container = try XCTUnwrap(webView(in: controller.view)?.superview)
            XCTAssertEqual(container.alpha, 0, "\(height)")
            postHeight(height, to: controller)
            XCTAssertEqual(container.alpha, 1, "message stays invisible after height \(height)")
        }
    }

    func test_finiteHeight_isApplied() {
        let controller = makeController()
        postHeight(200, to: controller)
        XCTAssertTrue(heightConstants(in: controller.view).contains(200))
    }

    func test_negativeInfinityHeight_isIgnored() {
        let controller = makeController()
        let before = heightConstants(in: controller.view)
        postHeight(-.infinity, to: controller)
        XCTAssertEqual(heightConstants(in: controller.view), before)
    }

    func test_nanHeight_isIgnored() {
        let controller = makeController()
        let before = heightConstants(in: controller.view)
        postHeight(.nan, to: controller)
        XCTAssertEqual(heightConstants(in: controller.view), before)
    }

    func test_positiveInfinityHeight_isIgnored() {
        let controller = makeController()
        let before = heightConstants(in: controller.view)
        postHeight(.infinity, to: controller)
        XCTAssertEqual(heightConstants(in: controller.view), before)
    }

    func test_negativeHeight_isIgnored() {
        let controller = makeController()
        let before = heightConstants(in: controller.view)
        postHeight(-50, to: controller)
        XCTAssertEqual(heightConstants(in: controller.view), before)
    }
}
