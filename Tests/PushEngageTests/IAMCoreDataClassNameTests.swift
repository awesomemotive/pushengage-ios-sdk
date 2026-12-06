import XCTest
import CoreData
@testable import PushEngage

/// Pins the Objective-C runtime names of the in-app messaging Core Data classes.
///
/// Apple's private `InAppMessagesCore` framework (loaded by PassKit, GameKit,
/// FinanceKitUI and ProximityReader) registers its own `IAMMessage : NSObject`.
/// When the SDK's class was also exposed to Objective-C as `IAMMessage`, the
/// runtime resolved the name to Apple's class whenever that framework loaded
/// first, and Core Data threw `"IAMMessage" is not a subclass of NSManagedObject`
/// on the first fetch or insert — crashing any host app that offers Apple Pay.
///
/// The Swift type names and the entity names stay as they are (so the on-disk
/// store needs no migration); only the Objective-C names carry the `PE` prefix.
final class IAMCoreDataClassNameTests: XCTestCase {

    private static let expectedClassNames: [String: String] = [
        "IAMMessage": "PEIAMMessage",
        "IAMDisplayRecord": "PEIAMDisplayRecord",
        "IAMAnalyticsEvent": "PEIAMAnalyticsEvent"
    ]

    // MARK: - Objective-C runtime names

    func test_objcRuntimeNames_arePEPrefixed() {
        XCTAssertEqual(NSStringFromClass(IAMMessage.self), "PEIAMMessage")
        XCTAssertEqual(NSStringFromClass(IAMDisplayRecord.self), "PEIAMDisplayRecord")
        XCTAssertEqual(NSStringFromClass(IAMAnalyticsEvent.self), "PEIAMAnalyticsEvent")
    }

    // MARK: - Model ↔ class mapping

    func test_model_entityNamesUnchanged_andMapToPEPrefixedClasses() throws {
        let model = try XCTUnwrap(IAMCoreDataManager.managedObjectModel)
        for (entityName, className) in Self.expectedClassNames {
            let entity = try XCTUnwrap(model.entitiesByName[entityName],
                                       "Entity '\(entityName)' must keep its name so existing stores open without migration")
            XCTAssertEqual(entity.managedObjectClassName, className)
        }
    }

    // MARK: - Collision with Apple's InAppMessagesCore

    /// No class name the model maps to may also be registered by Apple's framework.
    ///
    /// Checked by name rather than by resolving the class: inside the test process
    /// the SDK is always loaded before this test can load Apple's framework, so the
    /// SDK's class wins the lookup either way. In a host app that links PassKit the
    /// order is reversed and Apple's class wins — which is the crash.
    func test_modelClassNames_doNotCollideWithInAppMessagesCore() throws {
        let path = "/System/Library/PrivateFrameworks/InAppMessagesCore.framework/InAppMessagesCore"
        guard dlopen(path, RTLD_NOW) != nil else {
            throw XCTSkip("InAppMessagesCore is not present on this OS version")
        }
        guard let image = Self.loadedImagePath(containing: "InAppMessagesCore.framework/") else {
            throw XCTSkip("InAppMessagesCore loaded but its image path was not found")
        }

        var count: UInt32 = 0
        var appleClassNames = Set<String>()
        if let names = objc_copyClassNamesForImage(image, &count) {
            appleClassNames = Set((0..<Int(count)).map { String(cString: names[$0]) })
            free(names)
        }
        XCTAssertFalse(appleClassNames.isEmpty, "Expected InAppMessagesCore to register classes")

        let model = try XCTUnwrap(IAMCoreDataManager.managedObjectModel)
        for entity in model.entities {
            XCTAssertFalse(appleClassNames.contains(entity.managedObjectClassName),
                           "'\(entity.managedObjectClassName)' (entity \(entity.name ?? "?")) is also defined by "
                               + "Apple's InAppMessagesCore — Core Data would resolve Apple's class in apps that link PassKit")
        }
    }

    /// Full path of a loaded image (in the simulator it sits under the runtime root).
    private static func loadedImagePath(containing fragment: String) -> String? {
        var count: UInt32 = 0
        let names = objc_copyImageNames(&count)
        defer { free(names) }
        return (0..<Int(count)).map { String(cString: names[$0]) }.first { $0.contains(fragment) }
    }
}
