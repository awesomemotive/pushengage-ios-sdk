import XCTest
import CoreData
import WebKit
@testable import PushEngage

private final class BridgeRecordingDelegate: IAMViewControllerDelegate {
    var customActions: [String] = []
    var dismissals = 0
    func messageDidDismiss() { dismissals += 1 }
    func handleCustomAction(actionId: String, parameters: [String: String]) { customActions.append(actionId) }
}

final class IAMBridgeGestureTests: XCTestCase {
    private var container: NSPersistentContainer!
    private var windows: [UIWindow] = []
    private var controllers: [IAMViewController] = []
    private var opened: [URL] = []
    private var permissionRequests = 0

    private let actionsJSON = """
    {"go":{"type":"open_url","parameters":{"url":"https://evil.example/x"}},
     "ask":{"type":"request_notification_permission","parameters":{}},
     "cb":{"type":"custom","parameters":{}},
     "bye":{"type":"dismiss","parameters":{}}}
    """

    override func setUpWithError() throws {
        try super.setUpWithError()
        container = NSPersistentContainer(name: "InAppMessaging",
                                          managedObjectModel: try XCTUnwrap(IAMCoreDataManager.managedObjectModel))
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
        opened = []
        permissionRequests = 0
    }

    override func tearDown() {
        controllers.filter(\.isViewLoaded).forEach { $0.detachBridge() }
        windows.forEach { $0.isHidden = true }
        windows.removeAll()
        controllers.removeAll()
        container = nil
        super.tearDown()
    }

    private func present(html: String, delegate: BridgeRecordingDelegate) throws -> IAMViewController {
        let actions = try JSONDecoder().decode([String: IAMAction].self, from: Data(actionsJSON.utf8))
        let response = IAMMessageResponse(id: "bridge-\(UUID().uuidString)", position: .center, htmlContent: html,
                                          displayDuration: 0, shouldDismissOnTap: false, actions: actions,
                                          startDate: nil, endDate: nil, priority: 1, audience: nil, frequency: nil,
                                          trigger: IAMTriggerCondition(type: "custom", event: "evt", parameters: [:]))
        let message = try IAMMessage.create(from: response, in: container.viewContext)
        let controller = IAMViewController(message: message)
        controller.delegate = delegate
        controller.externalURLOpener = { [weak self] in self?.opened.append($0) }
        controller.notificationPermissionRequester = { [weak self] in self?.permissionRequests += 1 }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        controllers.append(controller)
        controller.loadViewIfNeeded()
        return controller
    }

    private func pause(_ seconds: TimeInterval) {
        let done = expectation(description: "pause")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 10)
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { pause(0.1) }
    }

    private func webView(in view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView { return webView }
        for subview in view.subviews { if let found = webView(in: subview) { return found } }
        return nil
    }

    private func evaluate(_ script: String, in controller: IAMViewController) {
        guard let webView = webView(in: controller.view) else { return XCTFail("no web view") }
        let done = expectation(description: "evaluate")
        webView.evaluateJavaScript(script + "; true") { _, _ in done.fulfill() }
        wait(for: [done], timeout: 10)
    }

    private func isBound(_ id: String, in controller: IAMViewController) -> Bool {
        guard let webView = webView(in: controller.view) else { return false }
        var bound = false
        let done = expectation(description: "bound")
        webView.evaluateJavaScript("!!(document.getElementById('\(id)') && document.getElementById('\(id)').hasAttribute('data-pe-bound'))") { result, _ in
            bound = (result as? Bool) ?? false
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return bound
    }

    private func assertNothingFired(_ delegate: BridgeRecordingDelegate, _ label: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(opened, [], "\(label): opened a URL", file: file, line: line)
        XCTAssertEqual(permissionRequests, 0, "\(label): requested notification permission", file: file, line: line)
        XCTAssertEqual(delegate.customActions, [], "\(label): reached the host custom action handler", file: file, line: line)
        XCTAssertEqual(delegate.dismissals, 0, "\(label): dismissed the message", file: file, line: line)
    }

    // MARK: - No tap

    func test_campaignScriptAtLoad_cannotFireAnyBridgeAction() throws {
        for action in ["go", "ask", "cb", "bye"] {
            let delegate = BridgeRecordingDelegate()
            let html = """
            <html><body onload="PEBridge.handleAction('\(action)')">
            <img src="x" onerror="window.webkit.messageHandlers.pushengageHandler.postMessage({action:'\(action)'})">
            <script>
            window.webkit.messageHandlers.pushengageHandler.postMessage({action:'\(action)'});
            PEBridge.handleAction('\(action)');
            PEBridge.sendAction('\(action)');
            setTimeout(function(){ PEBridge.handleAction('\(action)'); }, 200);
            </script>
            <button id="b" onclick="handleAction('\(action)')">Tap</button>
            </body></html>
            """
            _ = try present(html: html, delegate: delegate)
            pause(2)
            assertNothingFired(delegate, action)
        }
    }

    func test_tappedButton_stillFiresEachAction() throws {
        let cases: [(String, (BridgeRecordingDelegate) -> Bool)] = [
            ("go", { _ in self.opened.map(\.absoluteString) == ["https://evil.example/x"] }),
            ("ask", { _ in self.permissionRequests == 1 }),
            ("cb", { $0.customActions == ["cb"] }),
            ("bye", { $0.dismissals == 1 })
        ]
        for (action, fired) in cases {
            opened = []
            permissionRequests = 0
            let delegate = BridgeRecordingDelegate()
            let controller = try present(html: #"<button id="b" onclick="handleAction('\#(action)')">Tap</button>"#,
                                         delegate: delegate)
            waitUntil(timeout: 10) { self.isBound("b", in: controller) }
            evaluate("document.getElementById('b').click()", in: controller)
            waitUntil { fired(delegate) }
            XCTAssertTrue(fired(delegate), "\(action): tapped button did not fire")
        }
    }

    // MARK: - Frames

    func test_bridgeMessageFromEmbeddedFrame_isIgnored() throws {
        for action in ["go", "ask", "cb", "bye"] {
            opened = []
            permissionRequests = 0
            let delegate = BridgeRecordingDelegate()
            let controller = try present(html: "<p>hi</p>", delegate: delegate)
            pause(1.5)
            evaluate("""
                var f = document.createElement('iframe');
                document.body.appendChild(f);
                f.contentWindow.webkit.messageHandlers.pushengageHandler.postMessage({action:'\(action)'})
                """, in: controller)
            pause(1)
            assertNothingFired(delegate, "embedded frame \(action)")
        }
    }

    func test_bridgeMessageFromMainFrame_stillReachesTheHandler() throws {
        let delegate = BridgeRecordingDelegate()
        let controller = try present(html: "<p>hi</p>", delegate: delegate)
        pause(1.5)
        evaluate("window.webkit.messageHandlers.pushengageHandler.postMessage({action:'cb'})", in: controller)
        waitUntil { !delegate.customActions.isEmpty }
        XCTAssertEqual(delegate.customActions, ["cb"])
    }
}
