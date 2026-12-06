import XCTest
import CoreData
#if canImport(UIKit)
import UIKit
#endif
@testable import PushEngage

/// App-supplied offsets for `top`/`bottom` banners, so a banner can sit clear of the
/// host app's own navigation (a tab bar, a bottom toolbar). The app supplies a provider
/// (`setIAMInsetsProvider`) the SDK asks each time a banner is laid out.
/// Center and full-screen messages ignore it.
@MainActor
final class IAMBannerInsetsTests: XCTestCase {

    private let margin: CGFloat = 16

    override func tearDown() {
        IAMConfiguration.shared.bannerInsetsProvider = nil
        super.tearDown()
    }

    // MARK: - Choosing the value

    func testNoProviderMeansNoExtraInset() {
        XCTAssertEqual(resolve(.top), 0)
        XCTAssertEqual(resolve(.bottom), 0)
    }

    func testEachBannerUsesOnlyItsOwnEdge() {
        let provider = returning(UIEdgeInsets(top: 12, left: 99, bottom: 64, right: 99))
        XCTAssertEqual(resolve(.top, provider: provider), 12)
        XCTAssertEqual(resolve(.bottom, provider: provider), 64)
    }

    func testProviderIsToldWhichMessageAndPosition() {
        var seen: [(String, PEIAMPosition)] = []
        let provider: PEIAMInsetsProvider = { info in
            seen.append((info.messageId, info.position))
            return .zero
        }
        _ = resolve(.bottom, messageId: "camp-1", provider: provider)
        _ = resolve(.top, messageId: "camp-2", provider: provider)

        XCTAssertEqual(seen.map(\.0), ["camp-1", "camp-2"])
        XCTAssertEqual(seen.map(\.1), [.bottom, .top])
    }

    func testCenterAndFullScreenIgnoreInsetsAndNeverAskTheProvider() {
        var calls = 0
        let provider: PEIAMInsetsProvider = { _ in
            calls += 1
            return UIEdgeInsets(top: 50, left: 0, bottom: 50, right: 0)
        }

        XCTAssertEqual(resolve(.center, provider: provider), 0)
        XCTAssertEqual(resolve(.full, provider: provider), 0)
        XCTAssertEqual(calls, 0)
    }

    func testInvalidValuesBecomeZero() {
        for bad in [-10, CGFloat.nan, CGFloat.infinity, -CGFloat.infinity] {
            let provider = returning(UIEdgeInsets(top: bad, left: 0, bottom: bad, right: 0))
            XCTAssertEqual(resolve(.top, provider: provider), 0, "top \(bad)")
            XCTAssertEqual(resolve(.bottom, provider: provider), 0, "bottom \(bad)")
        }
    }

    /// A banner always keeps at least half of the usable height, so a wrong value
    /// can't push it off screen.
    func testInsetIsCappedAtHalfTheAvailableHeight() {
        let provider = returning(UIEdgeInsets(top: 0, left: 0, bottom: 5_000, right: 0))
        XCTAssertEqual(resolve(.bottom, provider: provider, availableHeight: 700), 350)
    }

    // MARK: - Layout

    /// iPhone 16 portrait: safe area 59 pt top / 34 pt bottom.
    private let phone = CGSize(width: 393, height: 852)
    private let safeTop: CGFloat = 59
    private let safeBottom: CGFloat = 34

    func testBottomBannerWithoutInsetIsUnchanged() {
        let frame = layout(pinnedToTop: false, extraInset: 0)
        XCTAssertEqual(frame.maxY, phone.height - safeBottom - margin, accuracy: 0.5)
    }

    func testBottomBannerSitsAboveTheInset() {
        let frame = layout(pinnedToTop: false, extraInset: 64)
        XCTAssertEqual(frame.maxY, phone.height - safeBottom - margin - 64, accuracy: 0.5)
    }

    func testTopBannerSitsBelowTheInset() {
        let frame = layout(pinnedToTop: true, extraInset: 44)
        XCTAssertEqual(frame.minY, safeTop + margin + 44, accuracy: 0.5)
    }

    func testInsetDoesNotChangeBannerWidth() {
        XCTAssertEqual(layout(pinnedToTop: false, extraInset: 64).width,
                       layout(pinnedToTop: false, extraInset: 0).width,
                       accuracy: 0.5)
    }

    // MARK: - Public API

    func testSettingAProviderAndClearingIt() {
        PushEngage.setIAMInsetsProvider { _ in .zero }
        XCTAssertNotNil(IAMConfiguration.shared.bannerInsetsProvider)

        PushEngage.setIAMInsetsProvider(nil)
        XCTAssertNil(IAMConfiguration.shared.bannerInsetsProvider)
    }

    // MARK: - Wiring into the message view controller

    func testBottomBannerControllerAsksTheProviderWhenLaidOut() throws {
        let store = try InMemoryStore()
        var asked: PEIAMMessageInfo?
        PushEngage.setIAMInsetsProvider { info in
            asked = info
            return UIEdgeInsets(top: 0, left: 0, bottom: 72, right: 0)
        }

        let controller = IAMViewController(message: try store.message(id: "bottom-1", position: .bottom))
        controller.loadViewIfNeeded()

        XCTAssertEqual(asked?.messageId, "bottom-1")
        XCTAssertEqual(asked?.position, .bottom)
        XCTAssertEqual(controller.bannerExtraInset, 72)
        controller.detachBridge()
    }

    func testCenterControllerHasNoExtraInset() throws {
        let store = try InMemoryStore()
        var calls = 0
        PushEngage.setIAMInsetsProvider { _ in
            calls += 1
            return UIEdgeInsets(top: 40, left: 0, bottom: 40, right: 0)
        }

        let controller = IAMViewController(message: try store.message(id: "center-1", position: .center))
        controller.loadViewIfNeeded()

        XCTAssertEqual(controller.bannerExtraInset, 0)
        XCTAssertEqual(calls, 0)
        controller.detachBridge()
    }

    // MARK: - Helpers

    private func resolve(_ position: IAMPosition,
                         messageId: String = "m1",
                         provider: PEIAMInsetsProvider? = nil,
                         availableHeight: CGFloat = 800) -> CGFloat {
        IAMBannerInsets.resolve(position: position,
                                messageId: messageId,
                                provider: provider,
                                availableHeight: availableHeight)
    }

    private func returning(_ insets: UIEdgeInsets) -> PEIAMInsetsProvider {
        { _ in insets }
    }

    private func layout(pinnedToTop: Bool, extraInset: CGFloat) -> CGRect {
        let host = UIView(frame: CGRect(origin: .zero, size: phone))

        let safeArea = UILayoutGuide()
        host.addLayoutGuide(safeArea)
        NSLayoutConstraint.activate([
            safeArea.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            safeArea.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            safeArea.topAnchor.constraint(equalTo: host.topAnchor, constant: safeTop),
            safeArea.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -safeBottom)
        ])

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(container)
        NSLayoutConstraint.activate([container.heightAnchor.constraint(equalToConstant: 70)])
        NSLayoutConstraint.activate(IAMViewController.bannerConstraints(container: container,
                                                                        host: host,
                                                                        safeArea: safeArea,
                                                                        pinnedToTop: pinnedToTop,
                                                                        standardMargin: margin,
                                                                        extraInset: extraInset))
        host.setNeedsLayout()
        host.layoutIfNeeded()
        return container.frame
    }
}

/// In-memory Core Data store for building `IAMMessage`s in tests.
private final class InMemoryStore {
    private let container: NSPersistentContainer

    init() throws {
        let model = try XCTUnwrap(IAMCoreDataManager.managedObjectModel)
        container = NSPersistentContainer(name: "InAppMessaging", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
    }

    func message(id: String, position: IAMPosition) throws -> IAMMessage {
        let response = IAMMessageResponse(
            id: id,
            position: position,
            htmlContent: "<html><body>hi</body></html>",
            displayDuration: 0,
            shouldDismissOnTap: false,
            actions: [:],
            startDate: nil,
            endDate: nil,
            priority: 1,
            audience: nil,
            frequency: nil,
            trigger: IAMTriggerCondition(type: "custom", event: "evt", parameters: ["k": "v"])
        )
        let message = try IAMMessage.create(from: response, in: container.viewContext)
        try container.viewContext.save()
        return message
    }
}
