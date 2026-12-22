import XCTest
import WebKit
@testable import PushEngage

private final class HeightRecorder: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var heights: [Double] = []
    var finished = false

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["id"] as? String == "contentHeight",
              let height = body["height"] as? Double else { return }
        heights.append(height)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
}

final class IAMHeightAfterScrollTests: XCTestCase {

    private var window: UIWindow!

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    private func spin(_ seconds: TimeInterval, until condition: () -> Bool = { false }) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    private func measure(after scrollOffset: CGFloat, overflowOnBody: Bool, quirks: Bool = false) throws -> Double {
        let recorder = HeightRecorder()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(recorder, name: "pushengageHandler")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 200), configuration: configuration)
        webView.navigationDelegate = recorder
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(webView)
        window.makeKeyAndVisible()
        let overflow = overflowOnBody ? "html,body{overflow-y:auto}" : ""
        webView.loadHTMLString("""
            \(quirks ? "" : "<!DOCTYPE html>")<html><head><meta name="viewport" content="width=device-width">
            <style>*{margin:0;padding:0}\(overflow)</style></head>
            <body><div style="height:600px">card</div></body></html>
            """, baseURL: nil)
        spin(10) { recorder.finished }

        spin(0.5)
        webView.evaluateJavaScript("window.scrollTo(0, \(scrollOffset)); document.body.scrollTop = \(scrollOffset);",
                                   completionHandler: nil)
        spin(0.3)
        var scrolled: Double = -1
        webView.evaluateJavaScript("Math.max(window.scrollY, document.body.scrollTop)") { result, _ in
            scrolled = (result as? Double) ?? -2
        }
        spin(3) { scrolled != -1 }
        XCTAssertEqual(scrolled, Double(scrollOffset), "precondition: the page is scrolled as requested")
        webView.evaluateJavaScript(IAMWebViewUtil.heightRemeasurementScript, completionHandler: nil)
        spin(3) { !recorder.heights.isEmpty }
        configuration.userContentController.removeScriptMessageHandler(forName: "pushengageHandler")
        return try XCTUnwrap(recorder.heights.last, "no height was reported")
    }

    func test_remeasurement_withoutScrolling_reportsTheFullContentHeight() throws {
        XCTAssertEqual(try measure(after: 0, overflowOnBody: true), 600)
    }

    func test_remeasurement_afterScrolling_stillReportsTheFullContentHeight() throws {
        XCTAssertEqual(try measure(after: 150, overflowOnBody: true), 600,
                       "the height shrank by the scrolled amount")
    }

    func test_remeasurement_afterScrollingAPageWithoutOverflowStyles_reportsTheFullContentHeight() throws {
        XCTAssertEqual(try measure(after: 150, overflowOnBody: false), 600)
    }

    func test_remeasurement_afterScrollingAQuirksModePage_reportsTheFullContentHeight() throws {
        XCTAssertEqual(try measure(after: 150, overflowOnBody: true, quirks: true), 600)
    }
}
