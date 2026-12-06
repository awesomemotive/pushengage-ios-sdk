import XCTest
import ObjectiveC
@testable import PushEngage
@testable import PushEngageExtension

/// Every Objective-C class the PushEngage modules register must use a name that can't
/// clash with another framework loaded into the host app.
///
/// The Objective-C runtime keeps one class list per process. A Swift class without an
/// explicit `@objc(Name)` registers under its module-qualified name
/// (`PushEngage.Goal` or `_TtC10PushEngage4Goal`), which can't collide. An explicit `@objc(Name)` registers the
/// bare `Name`, and if any other loaded image (an Apple framework, another SDK) uses the
/// same one, the runtime resolves only one of them. That is how `@objc(IAMMessage)`
/// collided with Apple's private `InAppMessagesCore` in apps that link PassKit and
/// crashed Core Data. Bare names must therefore carry the SDK's `PE` prefix.
final class ObjCRuntimeNameTests: XCTestCase {

    /// Bare names that predate this rule. Each needs a planned, compatible rename
    /// (it is public API for Objective-C apps); don't add to this list.
    private static let legacyAllowed: Set<String> = [
        "SubsciberDetailsResponse"
    ]

    func test_everyBareObjCClassName_isPEPrefixed() throws {
        let names = try sdkClassNames()
        XCTAssertFalse(names.isEmpty, "Expected the PushEngage modules to register classes")

        let offenders = names
            .filter { !Self.isModuleQualified($0) }   // Swift name with its module: safe
            .filter { !$0.hasPrefix("PE") }           // bare but SDK-prefixed: safe
            .filter { !Self.legacyAllowed.contains($0) }
            .sorted()

        XCTAssertEqual(offenders, [],
                       "These Objective-C class names have no PE prefix and can collide with other "
                           + "frameworks in the host app. Give them a PE-prefixed @objc(…) name: \(offenders)")
    }

    /// The renamed in-app messaging classes must stay under their PE names; this is the
    /// specific regression the check exists for.
    func test_inAppMessagingStorageClasses_areRegisteredUnderPENames() throws {
        let names = try sdkClassNames()
        for name in ["PEIAMMessage", "PEIAMDisplayRecord", "PEIAMAnalyticsEvent"] {
            XCTAssertTrue(names.contains(name), "\(name) should be registered with the Objective-C runtime")
        }
        for name in ["IAMMessage", "IAMDisplayRecord", "IAMAnalyticsEvent"] {
            XCTAssertFalse(names.contains(name), "\(name) must not be registered under a bare name")
        }
    }

    // MARK: - Helpers

    /// A Swift class without `@objc(Name)` is registered with its module in the name,
    /// either demangled (`PushEngage.Goal`) or mangled (`_TtC10PushEngage4Goal`),
    /// depending on the runtime. Either form can't collide with another image's class.
    private static func isModuleQualified(_ name: String) -> Bool {
        name.hasPrefix("_Tt") || name.contains(".")
    }

    /// Class names registered by the image(s) holding the PushEngage and
    /// PushEngageExtension modules. With Swift Package Manager tests these may be one
    /// image (the test bundle) or separate frameworks; anchor on a class from each.
    private func sdkClassNames() throws -> Set<String> {
        let anchors: [AnyClass] = [IAMMessage.self, PENotification.self, SubscriberDetailsResponse.self]
        let images = Set(anchors.compactMap { class_getImageName($0).map { String(cString: $0) } })
        XCTAssertFalse(images.isEmpty, "Could not find the images holding the PushEngage modules")

        var names = Set<String>()
        for image in images {
            var count: UInt32 = 0
            guard let list = objc_copyClassNamesForImage(image, &count) else { continue }
            defer { free(list) }
            for index in 0..<Int(count) {
                names.insert(String(cString: list[index]))
            }
        }

        // When the modules are linked into the test bundle, its own test classes share
        // the image. Those are Swift classes (module-qualified names), so they never
        // reach the bare-name check above.
        return names
    }
}
