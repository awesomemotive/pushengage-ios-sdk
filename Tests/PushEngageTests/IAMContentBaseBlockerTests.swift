import XCTest
import CoreData
import WebKit
@testable import PushEngage

private final class CountingHTTPServer {
    private let socketFD: Int32
    private let lock = NSLock()
    private var connections = 0
    let port: UInt16

    var connectionCount: Int {
        lock.lock(); defer { lock.unlock() }
        return connections
    }

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "CountingHTTPServer", code: 1) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            throw NSError(domain: "CountingHTTPServer", code: 2)
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        socketFD = fd
        port = UInt16(bigEndian: address.sin_port)

        Thread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { return }
                guard let self = self else { close(client); return }
                self.lock.lock(); self.connections += 1; self.lock.unlock()
                var buffer = [UInt8](repeating: 0, count: 4096)
                _ = read(client, &buffer, buffer.count)
                let reply = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                _ = reply.withCString { write(client, $0, strlen($0)) }
                close(client)
            }
        }.start()
    }

    deinit {
        shutdown(socketFD, SHUT_RDWR)
        close(socketFD)
    }
}

private final class LoadWaiter: NSObject, WKNavigationDelegate {
    var finished = false
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finished = true }
}

final class IAMContentBaseBlockerTests: XCTestCase {
    private var server: CountingHTTPServer!
    private var containers: [NSPersistentContainer] = []
    private var windows: [UIWindow] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try CountingHTTPServer()
    }

    override func tearDown() {
        windows.forEach { $0.isHidden = true }
        windows.removeAll()
        containers.removeAll()
        server = nil
        super.tearDown()
    }

    private func spin(upTo seconds: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    private func ruleList(forHost host: String) throws -> WKContentRuleList {
        var list: WKContentRuleList?
        var done = false
        IAMContentBaseBlocker.ruleList(forHost: host) { list = $0; done = true }
        spin(upTo: 10) { done }
        return try XCTUnwrap(list, "the rule list did not compile")
    }

    private func load(_ html: String, baseURL: URL, rules: WKContentRuleList?) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if let rules = rules { configuration.userContentController.add(rules) }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        webView.loadHTMLString(html, baseURL: baseURL)
        spin(upTo: 10) { waiter.finished }
        spin(upTo: 1) { false }
        withExtendedLifetime((webView, waiter)) {}
    }

    private var blockedBase: URL { URL(string: "http://127.0.0.1:\(server.port)/")! }

    private let relativeResources = """
        <html><head><link rel="stylesheet" href="probe.css"></head>
        <body><img src="probe.png"><img src="/images/probe.png"></body></html>
        """

    func test_withoutTheRules_relativeResourcesReachTheBaseHost() {
        load(relativeResources, baseURL: blockedBase, rules: nil)
        XCTAssertGreaterThan(server.connectionCount, 0, "control: the test server must see unblocked requests")
    }

    func test_rules_blockRelativeResourcesToTheBaseHost() throws {
        let rules = try ruleList(forHost: "127.0.0.1")
        load(relativeResources, baseURL: blockedBase, rules: rules)
        XCTAssertEqual(server.connectionCount, 0, "a relative resource reached the base host")
    }

    func test_rules_allowResourcesOnOtherHosts() throws {
        let rules = try ruleList(forHost: "127.0.0.1")
        load("<html><body><img src=\"http://localhost:\(server.port)/other.png\"></body></html>",
             baseURL: blockedBase, rules: rules)
        XCTAssertGreaterThan(server.connectionCount, 0, "a resource on another host was blocked")
    }

    func test_rules_doNotBlockAHostThatOnlySharesThePrefix() throws {
        let rules = try ruleList(forHost: "127.0.0")
        load(relativeResources, baseURL: blockedBase, rules: rules)
        XCTAssertGreaterThan(server.connectionCount, 0, "the rule matched more than the exact host")
    }

    private func presentMessage(html: String, contentBase: URL) -> IAMViewController {
        let container = NSPersistentContainer(name: "InAppMessaging",
                                              managedObjectModel: IAMCoreDataManager.managedObjectModel!)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        container.loadPersistentStores { _, error in XCTAssertNil(error) }
        containers.append(container)

        let message = IAMMessage(context: container.viewContext)
        message.id = "blocker-\(UUID().uuidString)"
        message.position = IAMPosition.center.rawValue
        message.htmlContent = html
        message.displayDuration = 0
        message.shouldDismissOnTap = false

        let controller = IAMViewController(message: message, contentBase: contentBase)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        controller.loadViewIfNeeded()
        spin(upTo: 3) { false }
        return controller
    }

    private var httpsBase: URL { URL(string: "https://127.0.0.1:\(server.port)/")! }

    func test_messageScreen_blocksRelativeResourcesToItsBaseHost() {
        let controller = presentMessage(html: "<html><body><p>x</p><img src=\"probe.png\"></body></html>",
                                        contentBase: httpsBase)
        XCTAssertEqual(server.connectionCount, 0, "the message screen let a relative resource reach its base host")
        controller.detachBridge()
    }

    func test_messageScreen_stillLoadsHttpsResourcesOnOtherHosts() {
        let controller = presentMessage(html: "<html><body><p>x</p><img src=\"https://localhost:\(server.port)/other.png\"></body></html>",
                                        contentBase: httpsBase)
        XCTAssertGreaterThan(server.connectionCount, 0, "control: the message screen must reach other https hosts")
        controller.detachBridge()
    }
}
