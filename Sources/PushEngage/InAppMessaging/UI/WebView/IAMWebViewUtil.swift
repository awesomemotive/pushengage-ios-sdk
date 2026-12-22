import Foundation
import WebKit

/// Utility for preparing in-app message HTML for WebView display.
///
/// Mirrors Android's `IAMWebViewUtil` step-for-step so that one
/// `htmlContent` payload renders and behaves identically on both platforms
/// (backend contract §4/§7.2). Authored HTML talks to the platform-neutral
/// `PEBridge` global; this file polyfills it onto the WebKit message handler.
enum IAMWebViewUtil {

    // MARK: - PEBridge polyfill (§7.2)

    /// Platform-neutral bridge: the SDK's scripts call `PEBridge.handleAction` /
    /// `PEBridge.reportHeight` and each platform maps them onto its native
    /// bridge. Injected at document start. The legacy `pushengageHandler`
    /// postMessage keeps working.
    static let bridgePolyfill = """
        (function() {
            if (window.PEBridge) return;
            function post(payload) {
                if (window.webkit && window.webkit.messageHandlers &&
                    window.webkit.messageHandlers.pushengageHandler) {
                    window.webkit.messageHandlers.pushengageHandler.postMessage(payload);
                }
            }
            window.PEBridge = {
                handleAction: function(id) {
                    post({ action: String(id) });
                },
                reportHeight: function(height) {
                    window.__peHeightReported = true;
                    post({ id: 'contentHeight', height: Math.ceil(Number(height) || 0) });
                }
            };
        })();
        """

    // MARK: - Minimal CSS

    /// MINIMAL injection only — the SDK renders authored HTML faithfully and
    /// must not restyle it (contract §4; mirrors Android). Stylesheet-level
    /// rules, so any author style (inline or more specific) wins:
    ///  - transparent page background: required so the message draws its own
    ///    card/banner surface over the app (contract §4 #3)
    ///  - img max-width safety cap: an image can never exceed the container
    ///    width, whatever the author forgot
    ///  - full-screen only: html/body pinned to 100% because WKWebView locks
    ///    vh to a stale viewport measured before layout (platform quirk,
    ///    contract §3.2), and body's direct children stretched to match.
    ///    Pinning the page alone is not enough: authored content is a single
    ///    content-height div, so the page filled but the div did not, and the
    ///    injected transparent background left the host app showing through
    ///    below it — a "full screen" takeover that covered only its content.
    ///    Mirrors what Android forces in IAMWebViewContainer's FULL branch.
    /// Nothing else: no resets, no container/button/text restyling, no
    /// overflow or height overrides — forcing those broke valid content
    /// (e.g. object-fit images painting over siblings).
    static func cssFixesForDisplay(fillsViewport: Bool) -> String {
        let fullScreenRule = fillsViewport
            ? "\n        html, body { height: 100% !important; margin: 0 !important; }"
              + "\n        body > * { min-height: 100% !important; }"
            : ""
        return """
        <style>
        html, body { background-color: transparent; }
        img { max-width: 100%; }\(fullScreenRule)
        </style>
        """
    }

    // MARK: - Height measurement

    /// Content-based height expression: the bottom edge of the lowest child
    /// of <body>. Deliberately avoids viewport-derived values
    /// (documentElement.clientHeight & friends) — the WebView starts tall, so
    /// those can never measure smaller than the current container and the
    /// message keeps its initial blank space forever.
    private static let contentHeightExpression = """
        (function() {
            var children = document.body.children;
            var scrolled = Math.max(window.scrollY || 0, document.body.scrollTop || 0);
            var bottom = 0;
            for (var i = 0; i < children.length; i++) {
                var rect = children[i].getBoundingClientRect();
                if (rect.bottom + scrolled > bottom) { bottom = rect.bottom + scrolled; }
            }
            return Math.ceil(bottom || document.body.offsetHeight);
        })()
        """

    /// Measurement injected at document end: reports the content height on
    /// load unless a height has already been reported.
    static let heightFallbackScript = """
        window.onload = function() {
            if (window.__peHeightReported) return;
            if (window.PEBridge && typeof window.PEBridge.reportHeight === 'function') {
                window.PEBridge.reportHeight(\(contentHeightExpression));
            }
        };
        """

    /// Safety measurement evaluated natively after the page load finishes:
    /// only acts when neither the content nor the onload fallback has
    /// reported a height yet.
    static let heightMeasurementScript = """
        (function() {
            if (window.__peHeightReported) return;
            window.__peHeightReported = true;
            var height = \(contentHeightExpression);
            if (window.webkit && window.webkit.messageHandlers &&
                window.webkit.messageHandlers.pushengageHandler) {
                window.webkit.messageHandlers.pushengageHandler.postMessage({
                    id: 'contentHeight',
                    height: height
                });
            }
        })();
        """

    /// Unconditional re-measurement for layout changes (e.g. rotation) where
    /// any previously reported height is stale. Selector-free — the legacy
    /// probe hardcoded `.modal`/`.banner`/`.sheet` CSS classes and broke on
    /// arbitrary authored content.
    static let heightRemeasurementScript = """
        (function() {
            var height = \(contentHeightExpression);
            if (window.webkit && window.webkit.messageHandlers &&
                window.webkit.messageHandlers.pushengageHandler) {
                window.webkit.messageHandlers.pushengageHandler.postMessage({
                    id: 'contentHeight',
                    height: height
                });
            }
        })();
        """

    // MARK: - Content policy

    /// Wires button taps without running campaign script: reads the action id
    /// from `onclick="PEBridge.handleAction('id')"` (or `data-pe-action-id`) as
    /// plain text and calls the bridge itself. Mirrors Android's ACTION_BINDING_JS.
    static let actionBindingScript = """
        (function() {
            var ID = /(?:handleAction|sendAction)\\(\\s*['"]([^'"]+)['"]/;
            function bind() {
                var els = document.querySelectorAll('[onclick],[data-pe-action-id]');
                for (var i = 0; i < els.length; i++) {
                    var el = els[i];
                    if (el.getAttribute('data-pe-bound')) continue;
                    var id = el.getAttribute('data-pe-action-id');
                    if (!id) {
                        var m = ID.exec(el.getAttribute('onclick') || '');
                        if (m) id = m[1];
                    }
                    if (!id) continue;
                    el.setAttribute('data-pe-bound', '1');
                    el.removeAttribute('onclick');
                    (function(actionId) {
                        el.addEventListener('click', function() {
                            if (window.PEBridge) window.PEBridge.handleAction(actionId);
                        });
                    })(id);
                }
            }
            if (document.readyState === 'loading') {
                document.addEventListener('DOMContentLoaded', bind);
            } else {
                bind();
            }
        })();
        """

    /// Content-Security-Policy placed as the first element of every prepared
    /// document. Mirrors Android's IAM navigation policy.
    static let contentPolicy: String =
        "<meta http-equiv=\"Content-Security-Policy\" content=\""
            + "default-src 'none'; "
            + "connect-src 'none'; "
            + "form-action 'none'; "
            + "frame-src https://www.youtube.com https://youtube.com https://www.youtube-nocookie.com; "
            + "media-src https:; "
            + "base-uri 'none'; "
            + "script-src 'none'; "
            + "img-src https: data:; "
            + "style-src 'unsafe-inline' https:; "
            + "font-src https: data:\">"

    /// The SDK's own scripts, injected by WebKit rather than the campaign document.
    static func sdkUserScripts() -> [WKUserScript] {
        [
            WKUserScript(source: bridgePolyfill, injectionTime: .atDocumentStart, forMainFrameOnly: true),
            WKUserScript(source: heightFallbackScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true),
            WKUserScript(source: actionBindingScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        ]
    }

    private static func insertPolicyFirst(_ html: String, policy: String) -> String {
        let trimmed = html.drop { $0.isWhitespace }
        if trimmed.lowercased().hasPrefix("<!doctype"), let close = trimmed.firstIndex(of: ">") {
            let afterDoctype = html.index(after: close)
            return String(html[..<afterDoctype]) + "\n" + policy + String(html[afterDoctype...])
        }
        return policy + "\n" + html
    }

    // MARK: - HTML preparation

    /// Prepares HTML content for WebView display: content policy, viewport
    /// meta, minimal CSS in <head>, and a DOCTYPE. The SDK's scripts are not
    /// part of the document; see `sdkUserScripts()`.
    /// - Parameter fillsViewport: true for full-screen messages, whose
    ///   content sizes itself against the viewport (100vh).
    static func prepareHtmlContent(_ htmlContent: String, fillsViewport: Bool = false) -> String {
        if htmlContent.isEmpty {
            PELogger.debug(
                className: String(describing: IAMWebViewUtil.self),
                message: "prepareHtmlContent: No content provided, returning default HTML"
            )
            return "<!DOCTYPE html><html><body><p>No content available</p></body></html>"
        }

        var prepared = ensureViewportMeta(htmlContent)

        let headInjection = cssFixesForDisplay(fillsViewport: fillsViewport)

        // Insert the CSS fixes. First occurrence only, so a
        // stray </head> or <body> token elsewhere in the content can't cause
        // the injection to be duplicated.
        if let headClose = prepared.range(of: "</head>") {
            prepared = prepared.replacingCharacters(in: headClose, with: "\(headInjection)\n</head>")
        } else if let bodyOpen = prepared.range(of: "<body") {
            prepared = prepared.replacingCharacters(in: bodyOpen, with: "<head>\(headInjection)</head><body")
        } else {
            prepared = "\(headInjection)\n\(prepared)"
        }

        // Ensure we have a DOCTYPE and basic HTML structure
        if !prepared.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<!doctype") {
            prepared = "<!DOCTYPE html>\n\(prepared)"
        }

        return insertPolicyFirst(prepared, policy: contentPolicy)
    }

    /// Adds a meta viewport tag to HTML content if missing. Matching and
    /// insertion rules mirror Android's `ensureViewportMeta`.
    static func ensureViewportMeta(_ htmlContent: String) -> String {
        if htmlContent.isEmpty {
            return htmlContent
        }

        // Already has a viewport meta tag? Match a real <meta name="viewport">
        // tag rather than the words "<meta" and "viewport" appearing anywhere
        // independently.
        if firstMatch(of: Self.viewportMeta, in: htmlContent) != nil {
            return htmlContent
        }

        let metaTag = "<meta name=\"viewport\" content=\"width=device-width, "
            + "initial-scale=1.0, maximum-scale=1.0, user-scalable=no\">"

        if let head = firstMatch(of: Self.headOpen, in: htmlContent) {
            // Existing <head ...> — insert the meta as its first child.
            return insert("\n    \(metaTag)", into: htmlContent, after: head)
        }
        if let body = firstMatch(of: Self.bodyOpen, in: htmlContent) {
            // No head but a <body ...> — wrap a head just before it.
            return insert("<head>\n    \(metaTag)\n</head>\n", into: htmlContent, before: body)
        }
        if let html = firstMatch(of: Self.htmlOpen, in: htmlContent) {
            // Opening <html ...> only — insert a head right after it.
            return insert("\n<head>\n    \(metaTag)\n</head>", into: htmlContent, after: html)
        }
        // Bare fragment — wrap into a full document.
        return "<!DOCTYPE html>\n<html>\n<head>\n    \(metaTag)\n</head>\n<body>\n\(htmlContent)\n</body>\n</html>"
    }

    // MARK: - Regex helpers

    private static let viewportMeta = regex(#"<meta[^<>]*name\s*=\s*["']viewport["']"#)
    private static let headOpen = regex("<head[^<>]*>")
    private static let bodyOpen = regex("<body")
    private static let htmlOpen = regex("<html[^<>]*>")

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are compile-time constants; a failure is a programmer error.
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func firstMatch(of regex: NSRegularExpression, in html: String) -> NSRange? {
        let range = NSRange(html.startIndex..., in: html)
        return regex.firstMatch(in: html, options: [], range: range)?.range
    }

    private static func insert(_ text: String, into html: String, after match: NSRange) -> String {
        guard let range = Range(match, in: html) else { return html }
        var result = html
        result.insert(contentsOf: text, at: range.upperBound)
        return result
    }

    private static func insert(_ text: String, into html: String, before match: NSRange) -> String {
        guard let range = Range(match, in: html) else { return html }
        var result = html
        result.insert(contentsOf: text, at: range.lowerBound)
        return result
    }
}
