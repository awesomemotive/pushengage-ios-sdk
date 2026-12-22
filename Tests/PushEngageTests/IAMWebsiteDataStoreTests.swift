import XCTest
import CoreData
import WebKit
@testable import PushEngage

private final class SilentDelegate: IAMViewControllerDelegate {
    func messageDidDismiss() {}
    func handleCustomAction(actionId: String, parameters: [String: String]) {}
}

final class IAMWebsiteDataStoreTests: XCTestCase {
    private var container: NSPersistentContainer!
    private var windows: [UIWindow] = []
    private var controllers: [IAMViewController] = []
    private let delegate = SilentDelegate()
    private let cookieDomain = "a9-isolation.example"

    override func setUpWithError() throws {
        try super.setUpWithError()
        container = NSPersistentContainer(name: "InAppMessaging",
                                          managedObjectModel: try XCTUnwrap(IAMCoreDataManager.managedObjectModel))
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
    }

    override func tearDown() {
        controllers.filter(\.isViewLoaded).forEach { $0.detachBridge() }
        windows.forEach { $0.isHidden = true }
        windows.removeAll()
        controllers.removeAll()
        for store in [WKWebsiteDataStore.default()] {
            deleteCookies(in: store)
        }
        container = nil
        super.tearDown()
    }

    private func present(html: String = "<p>hi</p>") throws -> (IAMViewController, WKWebView) {
        let response = IAMMessageResponse(id: "store-\(UUID().uuidString)", position: .center, htmlContent: html,
                                          displayDuration: 0, shouldDismissOnTap: false, actions: [:],
                                          startDate: nil, endDate: nil, priority: 1, audience: nil, frequency: nil,
                                          trigger: IAMTriggerCondition(type: "custom", event: "evt", parameters: [:]))
        let message = try IAMMessage.create(from: response, in: container.viewContext)
        let controller = IAMViewController(message: message)
        controller.delegate = delegate
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        controllers.append(controller)
        controller.loadViewIfNeeded()
        return (controller, try XCTUnwrap(webView(in: controller.view)))
    }

    private func webView(in view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView { return webView }
        for subview in view.subviews { if let found = webView(in: subview) { return found } }
        return nil
    }

    private func cookie(_ name: String) -> HTTPCookie {
        HTTPCookie(properties: [.domain: cookieDomain, .path: "/", .name: name, .value: "v",
                                .secure: "TRUE", .expires: Date().addingTimeInterval(3600)])!
    }

    private func set(_ cookie: HTTPCookie, in store: WKWebsiteDataStore) {
        let done = expectation(description: "set cookie")
        store.httpCookieStore.setCookie(cookie) { done.fulfill() }
        wait(for: [done], timeout: 10)
    }

    private func cookieNames(in store: WKWebsiteDataStore) -> [String] {
        var names: [String] = []
        let done = expectation(description: "get cookies")
        store.httpCookieStore.getAllCookies { cookies in
            names = cookies.filter { $0.domain.contains(self.cookieDomain) }.map(\.name).sorted()
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return names
    }

    private func deleteCookies(in store: WKWebsiteDataStore) {
        let done = expectation(description: "delete cookies")
        store.httpCookieStore.getAllCookies { cookies in
            let mine = cookies.filter { $0.domain.contains(self.cookieDomain) }
            let group = DispatchGroup()
            for cookie in mine {
                group.enter()
                DispatchQueue.main.async { store.httpCookieStore.delete(cookie) { group.leave() } }
            }
            group.notify(queue: .main) { done.fulfill() }
        }
        wait(for: [done], timeout: 10)
    }

    func test_messageWebView_doesNotUseTheHostsPersistentStore() throws {
        let (_, webView) = try present()
        let store = webView.configuration.websiteDataStore
        XCTAssertFalse(store.isPersistent)
        XCTAssertFalse(store === WKWebsiteDataStore.default())
    }

    func test_everyMessageWebView_sharesOneStore() throws {
        let (_, first) = try present()
        let (_, second) = try present()
        XCTAssertTrue(first.configuration.websiteDataStore === second.configuration.websiteDataStore)
    }

    func test_hostCookies_areInvisibleToMessages_andMessageCookies_stayOutOfTheHost() throws {
        set(cookie("host_session"), in: .default())
        let (_, webView) = try present()
        let messageStore = webView.configuration.websiteDataStore

        XCTAssertFalse(cookieNames(in: messageStore).contains("host_session"), "message store sees the host's cookie")

        set(cookie("campaign_tracker"), in: messageStore)
        XCTAssertFalse(cookieNames(in: .default()).contains("campaign_tracker"), "campaign cookie reached the host's store")
        if messageStore !== WKWebsiteDataStore.default() { deleteCookies(in: messageStore) }
    }

    func test_messageContent_stillRenders() throws {
        let (controller, webView) = try present(html: #"<img id="i" src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" width="10" height="10"><p>hi</p>"#)
        _ = controller
        var rendered = false
        let deadline = Date().addingTimeInterval(10)
        while !rendered, Date() < deadline {
            let done = expectation(description: "eval")
            webView.evaluateJavaScript("document.readyState === 'complete' && document.getElementById('i').complete") { result, _ in
                rendered = (result as? Bool) ?? false
                done.fulfill()
            }
            wait(for: [done], timeout: 10)
            if !rendered { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        }
        XCTAssertTrue(rendered)
    }
}
