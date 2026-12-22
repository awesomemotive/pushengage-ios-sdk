import XCTest
import Darwin
@testable import PushEngage

private final class LoopbackHeaderRecorder {
    private var listener: Int32 = -1
    private(set) var port: UInt16 = 0
    private let lock = NSLock()
    private var heads: [String] = []

    var requestHeads: [String] {
        lock.lock(); defer { lock.unlock() }
        return heads
    }

    func start() {
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        listen(listener, 8)
        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(listener, $0, &length) }
        }
        port = UInt16(bigEndian: bound.sin_port)
        let fd = listener
        DispatchQueue.global().async { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { return }
                DispatchQueue.global().async { self?.serve(client) }
            }
        }
    }

    private func serve(_ client: Int32) {
        var timeout = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: 8192)
        let count = read(client, &buffer, buffer.count)
        if count > 0, let text = String(bytes: buffer[0..<count], encoding: .utf8) {
            lock.lock(); heads.append(text); lock.unlock()
        }
        let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
        _ = response.withCString { write(client, $0, strlen($0)) }
        close(client)
    }

    func stop() {
        if listener >= 0 { close(listener); listener = -1 }
    }
}

final class IAMNetworkHostPolicyTests: XCTestCase {

    private static let suiteName = "IAMNetworkHostPolicyTests"
    private var prefs: IAMPrefs!
    private var configuration: IAMConfiguration!
    private var service: IAMNetworkServiceImpl!
    private let stagingBase = "https://staging-dexter2.pushengage.com/p/v1/"
    private let hostileHosts = [
        "https://api.hostapp.example/account/delete#",
        "https://api.hostapp.example/transfer?amount=1&",
        "http://campaigns.example.com/p/v1/",
        "ftp://campaigns.example.com/p/v1/",
        "not a url",
        "https:///p/v1/"
    ]

    override func setUpWithError() throws {
        try super.setUpWithError()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        prefs = IAMPrefs(defaults: defaults)
        configuration = IAMConfiguration()
        configuration.siteKey = "site-key-1"
        configuration.environment = .staging
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [IAMURLProtocolStub.self]
        IAMURLProtocolStub.reset()
        service = IAMNetworkServiceImpl(session: URLSession(configuration: sessionConfiguration),
                                        prefs: prefs, configuration: configuration)
    }

    override func tearDown() {
        IAMURLProtocolStub.reset()
        UserDefaults(suiteName: Self.suiteName)?.removePersistentDomain(forName: Self.suiteName)
        super.tearDown()
    }

    private func metadata(cdn: String, analytics: String) -> String {
        let encode: (String) -> String = { String(data: try! JSONEncoder().encode($0), encoding: .utf8)! }
        return #"{"error_code":0,"data":{"version":"v-3","site_id":1,"iam_status":"active","api":{"backend_cdn":\#(encode(cdn)),"iam_analytics":\#(encode(analytics)),"backend":"","log":""}}}"#
    }

    private func sync(cdn: String, analytics: String) -> (Result<IAMCampaignSyncResult, Error>?, [URL]) {
        IAMURLProtocolStub.reset()
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns/metadata", body: metadata(cdn: cdn, analytics: analytics))
        IAMURLProtocolStub.stub(pathContaining: "iam/campaigns?", body: #"{"error_code":0,"data":[]}"#)
        IAMURLProtocolStub.stub(pathContaining: "delete", body: #"{"error_code":0,"data":[]}"#)
        IAMURLProtocolStub.stub(pathContaining: "transfer", body: #"{"error_code":0,"data":[]}"#)
        var result: Result<IAMCampaignSyncResult, Error>?
        let done = expectation(description: "sync")
        service.syncCampaigns(siteKey: "site-key-1", storedVersion: nil) { syncResult in
            result = syncResult
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return (result, IAMURLProtocolStub.requests.compactMap(\.url))
    }

    private func report() -> [URL] {
        IAMURLProtocolStub.reset()
        IAMURLProtocolStub.stub(pathContaining: "", body: "{}")
        let done = expectation(description: "report")
        service.reportAnalytics(payloads: [IAMAnalyticsPayload(campaignId: "c-1", impression: 1, click: 0)]) { _ in
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return IAMURLProtocolStub.requests.compactMap(\.url)
    }

    // MARK: - Server-supplied hosts

    func test_hostileCampaignsHost_isIgnored_andTheBaseHostIsUsed() throws {
        for host in hostileHosts {
            let (result, urls) = sync(cdn: host, analytics: "https://analytics.example.com/p/v1/")
            XCTAssertNoThrow(try XCTUnwrap(result).get(), host)
            let campaignsURL = try XCTUnwrap(urls.last, host)
            XCTAssertTrue(campaignsURL.absoluteString.hasPrefix(stagingBase + "iam/campaigns?"),
                          "\(host) -> \(campaignsURL.absoluteString)")
        }
    }

    func test_hostileAnalyticsHost_isNotAdopted() throws {
        for host in hostileHosts {
            let (result, _) = sync(cdn: "https://campaigns.example.com/p/v1/", analytics: host)
            XCTAssertEqual(try XCTUnwrap(result).get().analyticsHost, stagingBase, host)
        }
    }

    func test_validServerHosts_areStillUsed() throws {
        let (result, urls) = sync(cdn: "https://campaigns.example.com/p/v1/", analytics: "HTTPS://analytics.example.com/p/v1/")
        XCTAssertEqual(try XCTUnwrap(result).get().analyticsHost, "HTTPS://analytics.example.com/p/v1/")
        XCTAssertTrue(try XCTUnwrap(urls.last).absoluteString.hasPrefix("https://campaigns.example.com/p/v1/iam/campaigns?"))
    }

    func test_persistedHostileAnalyticsHost_fallsBackToTheBaseHost() throws {
        for host in hostileHosts {
            prefs.iamAnalyticsUrl = host
            let url = try XCTUnwrap(report().first, host)
            XCTAssertTrue(url.absoluteString.hasPrefix(stagingBase + "iam/campaigns/analytics"), "\(host) -> \(url.absoluteString)")
        }
        prefs.iamAnalyticsUrl = "https://analytics.example.com/p/v1/"
        XCTAssertTrue(try XCTUnwrap(report().first).absoluteString.hasPrefix("https://analytics.example.com/p/v1/iam/campaigns/analytics"))
    }

    func test_persistedHostileBaseHost_fallsBackToTheEnvironmentDefault() {
        for host in hostileHosts {
            prefs.iamBaseUrl = host
            XCTAssertEqual(service.metadataBaseUrl(), stagingBase, host)
        }
        prefs.iamBaseUrl = "https://iam.example.com/p/v1/"
        XCTAssertEqual(service.metadataBaseUrl(), "https://iam.example.com/p/v1/")
    }

    // MARK: - Session

    func test_defaultSession_neverSendsTheHostAppsCookies() throws {
        let server = LoopbackHeaderRecorder()
        server.start()
        defer { server.stop() }
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(server.port)/iam/campaigns"))
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: "127.0.0.1", .path: "/", .name: "host_session",
                                                           .value: "secret", .expires: Date().addingTimeInterval(600)]))
        HTTPCookieStorage.shared.setCookie(cookie)
        defer { HTTPCookieStorage.shared.deleteCookie(cookie) }

        let session = IAMNetworkServiceImpl().session
        let done = expectation(description: "request")
        session.dataTask(with: url) { _, _, _ in done.fulfill() }.resume()
        wait(for: [done], timeout: 10)

        let head = try XCTUnwrap(server.requestHeads.first)
        XCTAssertFalse(head.contains("host_session"), "request carried the host app's cookie:\n\(head)")
        XCTAssertFalse(session === URLSession.shared)
        XCTAssertNil(session.configuration.urlCache)
    }
}
