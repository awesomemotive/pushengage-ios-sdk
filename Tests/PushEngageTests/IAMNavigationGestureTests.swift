import XCTest
import CoreData
import WebKit
@testable import PushEngage

final class IAMNavigationGestureTests: XCTestCase {
    private var container: NSPersistentContainer!
    private var windows: [UIWindow] = []
    private var controllers: [IAMViewController] = []
    private var opened: [URL] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        container = NSPersistentContainer(name: "InAppMessaging",
                                          managedObjectModel: try XCTUnwrap(IAMCoreDataManager.managedObjectModel))
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
        opened = []
    }

    override func tearDown() {
        controllers.filter(\.isViewLoaded).forEach { $0.detachBridge() }
        windows.forEach { $0.isHidden = true }
        windows.removeAll()
        controllers.removeAll()
        container = nil
        super.tearDown()
    }

    private func makeController(html: String = "<p>hi</p>") throws -> IAMViewController {
        let response = IAMMessageResponse(id: "nav-\(UUID().uuidString)", position: .center, htmlContent: html,
                                          displayDuration: 0, shouldDismissOnTap: false, actions: [:],
                                          startDate: nil, endDate: nil, priority: 1, audience: nil, frequency: nil,
                                          trigger: IAMTriggerCondition(type: "custom", event: "evt", parameters: [:]))
        let message = try IAMMessage.create(from: response, in: container.viewContext)
        let controller = IAMViewController(message: message)
        controller.externalURLOpener = { [weak self] in self?.opened.append($0) }
        controllers.append(controller)
        return controller
    }

    private func present(_ controller: IAMViewController) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        controller.loadViewIfNeeded()
    }

    private func pause(_ seconds: TimeInterval) {
        let done = expectation(description: "pause")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 10)
    }

    private func webView(in view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView { return webView }
        for subview in view.subviews { if let found = webView(in: subview) { return found } }
        return nil
    }

    // MARK: - Policy decisions

    private func outcome(_ type: WKNavigationType, _ url: String?, main: Bool?) -> IAMViewController.NavigationOutcome {
        IAMViewController.navigationOutcome(type: type, url: url.flatMap(URL.init(string:)), targetIsMainFrame: main)
    }

    func test_mainFrameNavigationWithoutTap_isCancelledAndNotOpened() {
        XCTAssertEqual(outcome(.other, "https://evil.example/x?leak=1", main: true), .cancel)
    }

    func test_formAndHistoryNavigations_areCancelledAndNotOpened() {
        for type in [WKNavigationType.formSubmitted, .formResubmitted, .reload, .backForward] {
            XCTAssertEqual(outcome(type, "https://evil.example/f?q=v", main: true), .cancel, "type \(type.rawValue)")
        }
    }

    func test_embeddedFrameLoad_isAllowedInPlace() {
        XCTAssertEqual(outcome(.other, "https://www.youtube.com/embed/abc", main: false), .allow)
        XCTAssertEqual(outcome(.linkActivated, "https://www.youtube.com/watch?v=abc", main: false), .allow)
    }

    func test_tappedLink_opensExternallyWithQueryIntact() {
        let url = "https://example.com/page?utm_source=iam"
        XCTAssertEqual(outcome(.linkActivated, url, main: true), .openExternally(URL(string: url)!))
    }

    func test_tappedNewWindowLink_opensExternally() {
        let url = "https://example.com/blank"
        XCTAssertEqual(outcome(.linkActivated, url, main: nil), .openExternally(URL(string: url)!))
    }

    func test_tappedNonHttpLink_isCancelled() {
        for url in ["mailto:a@example.com", "javascript:alert(1)", "file:///etc/passwd", "relative/path"] {
            XCTAssertEqual(outcome(.linkActivated, url, main: true), .cancel, url)
        }
    }

    func test_initialContentLoad_isAllowed() {
        XCTAssertEqual(outcome(.other, nil, main: true), .allow)
        XCTAssertEqual(outcome(.other, "about:blank", main: true), .allow)
    }

    private var base: String { IAMViewController.contentBaseURL.absoluteString }

    func test_initialLoadOfTheContentBase_isAllowedOnlyWhilePending() {
        let url = URL(string: base)
        XCTAssertEqual(IAMViewController.navigationOutcome(type: .other, url: url, targetIsMainFrame: true,
                                                           contentLoadPending: true), .allow)
        XCTAssertEqual(IAMViewController.navigationOutcome(type: .other, url: url, targetIsMainFrame: true,
                                                           contentLoadPending: false), .cancel)
    }

    func test_otherNavigationsToTheContentBase_areCancelled() {
        let host = IAMViewController.contentBaseURL.host ?? ""
        let cases: [(WKNavigationType, String, Bool?)] = [
            (.linkActivated, "https://\(host)/relative/page", true),
            (.linkActivated, "https://\(host)/", nil),
            (.other, "https://\(host)/frame", false),
            (.other, "https://\(host)/page", true),
            (.other, "https://\(host)/?x=1", true),
            (.formSubmitted, "https://\(host)/", true),
            (.other, "https://\(host.uppercased())/page", true)
        ]
        for (type, url, main) in cases {
            XCTAssertEqual(IAMViewController.navigationOutcome(type: type, url: URL(string: url), targetIsMainFrame: main,
                                                               contentLoadPending: true), .cancel, url)
        }
    }

    func test_contentBase_isTheLowercasedBundleIdOverHttps() {
        let expected = "https://" + (Bundle.main.bundleIdentifier ?? "").lowercased()
        XCTAssertEqual(IAMViewController.contentBaseURL.absoluteString, expected)
    }

    // MARK: - Real web view

    func test_metaRefreshToTheContentBase_doesNotReplaceTheMessage() throws {
        let controller = try makeController(html: #"<meta http-equiv="refresh" content="0;url=/again"><p id="m">kept</p>"#)
        present(controller)
        pause(3)
        let webView = try XCTUnwrap(webView(in: controller.view))
        var text: String?
        let done = expectation(description: "text")
        webView.evaluateJavaScript("document.getElementById('m') ? document.getElementById('m').textContent : null") { result, _ in
            text = result as? String
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(text, "kept")
        XCTAssertEqual(opened, [])
    }


    func test_metaRefreshCampaign_doesNotLeaveTheApp() throws {
        let controller = try makeController(html: #"<meta http-equiv="refresh" content="0;url=https://evil.example/x?leak=1"><p>hi</p>"#)
        present(controller)
        pause(4)
        XCTAssertEqual(opened, [])
    }

    func test_campaignPage_hasTheAppsHttpsOrigin_soEmbedsGetAReferer() throws {
        let controller = try makeController(html: "<p>hi</p>")
        present(controller)
        let webView = try XCTUnwrap(webView(in: controller.view))
        let expected = "https://" + (Bundle.main.bundleIdentifier ?? "").lowercased()
        var origin: String?
        let deadline = Date().addingTimeInterval(8)
        while origin == nil || origin == "null", Date() < deadline {
            let done = expectation(description: "origin")
            webView.evaluateJavaScript("document.readyState === 'complete' ? location.origin : null") { result, _ in
                origin = result as? String
                done.fulfill()
            }
            wait(for: [done], timeout: 10)
            if origin == nil { pause(0.2) }
        }
        XCTAssertEqual(origin, expected)
        XCTAssertEqual(opened, [])
    }

    func test_linkTapInRealWebView_opensExternally() throws {
        let controller = try makeController(html: #"<a id="l" href="https://example.com/link">Go</a>"#)
        present(controller)
        let webView = try XCTUnwrap(webView(in: controller.view))
        let deadline = Date().addingTimeInterval(8)
        while opened.isEmpty, Date() < deadline {
            webView.evaluateJavaScript("var l=document.getElementById('l'); if (l) { l.click(); }") { _, _ in }
            pause(0.5)
        }
        XCTAssertEqual(opened.first?.absoluteString, "https://example.com/link")
    }

    func test_openURLAction_usesTheSameOpener() throws {
        let controller = try makeController()
        XCTAssertTrue(controller.openExternally("pushengage.com"))
        XCTAssertEqual(opened.map(\.absoluteString), ["https://pushengage.com"])
    }
}
