import UIKit

/// Where a banner in-app message is shown, as designed on the PushEngage dashboard.
/// Center and full-screen messages don't use a `PEIAMInsetsProvider`, so they have no case.
@objc public enum PEIAMPosition: Int {
    /// Banner pinned to the top of the screen.
    case top
    /// Banner pinned to the bottom of the screen.
    case bottom
}

/// The message the SDK is about to lay out, passed to a `PEIAMInsetsProvider`.
@objc public final class PEIAMMessageInfo: NSObject {
    /// The in-app campaign's ID.
    @objc public let messageId: String
    /// Where the banner is shown.
    @objc public let position: PEIAMPosition

    init(messageId: String, position: PEIAMPosition) {
        self.messageId = messageId
        self.position = position
        super.init()
    }
}

/// Returns the extra space a banner should keep from the screen edge, in points,
/// on top of the safe area and the SDK's own margin. Only `top` is read for top
/// banners and only `bottom` for bottom banners; `left` and `right` are ignored.
///
/// Called on the main actor right before each `top`/`bottom` banner is laid out,
/// and again whenever the screen size or device orientation changes while it shows,
/// so it can measure the app's current layout (for example its tab bar). It isn't
/// called at other times, so a tab bar that hides or appears mid-display doesn't move
/// the banner until one of those happens. Keep it quick. The SDK keeps the provider until you replace it or pass `nil`, so capture
/// view controllers weakly (`[weak self]`).
public typealias PEIAMInsetsProvider = @MainActor (_ message: PEIAMMessageInfo) -> UIEdgeInsets

/// Picks the extra offset for a banner from the app's provider.
enum IAMBannerInsets {

    /// No provider means 0 (the standard layout). Center and full-screen messages
    /// always get 0, and the provider isn't asked. Negative and non-finite values
    /// become 0, and the result is capped at half of `availableHeight` so a wrong
    /// value can't push a banner off screen.
    @MainActor
    static func resolve(position: IAMPosition,
                        messageId: String,
                        provider: PEIAMInsetsProvider?,
                        availableHeight: CGFloat) -> CGFloat {
        let publicPosition: PEIAMPosition
        switch position {
        case .top: publicPosition = .top
        case .bottom: publicPosition = .bottom
        case .center, .full: return 0
        }

        guard let provider else { return 0 }
        let insets = provider(PEIAMMessageInfo(messageId: messageId, position: publicPosition))
        let value = publicPosition == .top ? insets.top : insets.bottom
        guard value.isFinite, value > 0 else { return 0 }
        return min(value, max(0, availableHeight) / 2)
    }
}
