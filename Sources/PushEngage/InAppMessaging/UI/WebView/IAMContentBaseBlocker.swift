import Foundation
import WebKit

/// Blocks every subresource request to the host of the message's base URL.
enum IAMContentBaseBlocker {

    private static var compiled: [String: WKContentRuleList] = [:]
    private static var waiting: [String: [(WKContentRuleList?) -> Void]] = [:]

    private static let blockedResourceTypes = [
        "image", "style-sheet", "script", "font", "raw", "svg-document", "media"
    ]

    private static func rules(blockingHost host: String) -> String {
        let escapedHost = host.lowercased().map { character -> String in
            character.isLetter || character.isNumber || character == "-" ? String(character) : "\\" + String(character)
        }.joined()
        let rules: [[String: Any]] = [[
            "trigger": [
                "url-filter": "^[a-z]+://" + escapedHost + "[:/]",
                "resource-type": blockedResourceTypes
            ],
            "action": ["type": "block"]
        ]]
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    /// Main thread only. Calls back at once when the list is already compiled.
    static func ruleList(forHost host: String, completion: @escaping (WKContentRuleList?) -> Void) {
        let key = host.lowercased()
        if let list = compiled[key] {
            completion(list)
            return
        }
        if waiting[key] != nil {
            waiting[key]?.append(completion)
            return
        }
        waiting[key] = [completion]

        guard let store = WKContentRuleListStore.default() else {
            finish(key, with: nil, error: nil)
            return
        }
        store.compileContentRuleList(forIdentifier: "pushengage-iam-content-base-" + key,
                                     encodedContentRuleList: rules(blockingHost: key)) { list, error in
            DispatchQueue.main.async { finish(key, with: list, error: error) }
        }
    }

    private static func finish(_ key: String, with list: WKContentRuleList?, error: Error?) {
        if let list = list {
            compiled[key] = list
        } else {
            PELogger.error(className: String(describing: IAMContentBaseBlocker.self),
                           message: "Content base rules failed to compile: \(error?.localizedDescription ?? "no store")")
        }
        let callbacks = waiting.removeValue(forKey: key) ?? []
        callbacks.forEach { $0(list) }
    }
}
