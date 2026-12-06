//
//  PENotification.swift
//  PushEngage
//
//  Created by Abhishek on 28/05/21.
//

import Foundation

public typealias PENotificationDisplayNotification = (_ notification: PENotification?) -> Void

@objc public enum ActionType: Int {
    case opened
    case taken
}

@objcMembers
@objc public class PENotification: NSObject {
    
    var timeoutTimer: Timer?
    public var completionBlock: PENotificationDisplayNotification?
    internal(set)public var title: String?
    internal(set)public var body: String?
    internal(set)public var badge: Int?
    internal(set)public var sound: String?
    internal(set)public var mutableContent: Int
    internal(set)public var contentAvailable: Int
    internal(set)public var category: String?
    internal(set)public var threadId: String?
    internal(set)public var targetContentId: String?
    internal(set)public var tag: String
    internal(set)public var attachmentURL: String?
    internal(set)public var launchURL: String?
    internal(set)public var isSponsored: Int

    @available(*, deprecated, renamed: "isSponsored")
    public var isSponsered: Int { isSponsored }
    internal(set)public var badgeIncrement: Int?
    internal(set)public var additionalData: [String: String]?
    internal(set)public var actionButtons: [PEActionButton]?
    internal(set)public var subtitle: String?
    internal(set)public var rawPayload: [AnyHashable: Any]
    internal(set)public var deeplinking: String?
    var postback: AnyCodable?
    
    package init(userInfo: [AnyHashable: Any]) {
        var parsedValue: PEPayload? = Utility.parse(typeof: PEPayload.self,
                                                    payload: userInfo)
        self.threadId = parsedValue?.aps?.threadID
        self.rawPayload = userInfo
        self.mutableContent = parsedValue?.aps?.mutableContent ?? 0
        self.contentAvailable = parsedValue?.aps?.contentAvailable ?? 0
        self.category = parsedValue?.aps?.category
        self.targetContentId = parsedValue?.aps?.targetContentID
        self.tag = parsedValue?.custom?.tag ?? ""
        self.attachmentURL = parsedValue?.custom?.attachmentURL
        self.launchURL = parsedValue?.custom?.launchURL
        self.isSponsored = parsedValue?.custom?.isSponsered ?? 0
        self.badgeIncrement = parsedValue?.custom?.badgeIncrement 
        self.additionalData = parsedValue?.custom?.additionalData
        self.postback = parsedValue?.custom?.postback
        self.deeplinking = parsedValue?.custom?.deeplinking
        self.actionButtons = parsedValue?.custom?
                             .actionButtons?
                             .compactMap { return PEActionButton(id: $0.id, title: $0.text) }
        super.init()
        self.setUpAlert(from: parsedValue)
        parsedValue = nil
    }
    
    private func setUpAlert(from notification: PEPayload?) {
        if notification?.aps?.alert == nil {
            self.title = notification?.custom?.title
            self.body = notification?.custom?.body
            self.badge = notification?.custom?.badge
            self.subtitle = notification?.custom?.subtitle
            self.sound = notification?.custom?.sound
        } else {
            self.title = notification?.aps?.alert?.title
            self.body = notification?.aps?.alert?.body
            self.badge = notification?.aps?.badge
            self.subtitle = notification?.aps?.alert?.subtitle
            self.sound = notification?.aps?.sound
        }
    }
    
    public class PEActionButton {
        public let id: String
        public let title: String

        package init(id: String,
             title: String) {
            self.id = id
            self.title = title
        }
    }
    
    deinit {
        releaseTimer()
        PELogger.debug(className: String(describing: PENotification.self),
                       message: "PENotification is deinitalized")
    }

    // MARK: - will show in foreground
    
    package func timeOutTimerSetup() {
        // Strong capture is required: the timer is what keeps the notification
        // alive for the display window. completionTask invalidates the timer,
        // which releases the block and ends the retention.
        timeoutTimer = Timer(timeInterval: 25.0, repeats: false) { _ in
            self.completionTask(notification: self)
        }
    }

    package func setCompletion(for block: @escaping PENotificationDisplayNotification) {
        completionBlock = block
    }
    
    package func getCompletionBlock() -> PENotificationDisplayNotification {
        let block = { [weak self] (notification: PENotification?) -> Void in
            self?.completionTask(notification: notification)
        }
        return block
    }
    
    func completionTask(notification: PENotification?) {
        timeoutTimer?.invalidate()
        if completionBlock != nil {
            completionBlock?(notification)
            completionBlock = nil
        }
    }
    
    func releaseTimer() {
        if completionBlock != nil && timeoutTimer != nil {
            timeoutTimer?.invalidate()
            timeoutTimer = nil
        }
    }
    
    package func startTimeoutTimer() {
        if let unWrapTimeout = timeoutTimer {
            // Main run loop: the caller's thread (e.g. the UNUserNotificationCenter
            // delegate queue) has no spinning run loop, so a timer added there never fires.
            RunLoop.main.add(unWrapTimeout, forMode: .common)
        }
    }

}

@objcMembers
@objc public class PENotificationOpenResult: NSObject {
   
    public var notification: PENotification
    public var notificationAction: PENotificationAction

    public init(notification: PENotification,
                notificationAction: PENotificationAction) {
        self.notification = notification
        self.notificationAction = notificationAction
        super.init()
    }

    @available(*, deprecated, renamed: "init(notification:notificationAction:)")
    public convenience init(notification: PENotification,
                            notficationAction: PENotificationAction) {
        self.init(notification: notification, notificationAction: notficationAction)
    }
}

@objcMembers
@objc(PEnotificationAction) public class PENotificationAction: NSObject {

    internal(set) public var actionID: String?
    public var actionType: ActionType
    /// The link of what was tapped: the notification's deep link or launch URL for a
    /// body tap, or the button's link for a button whose action is a link. `nil` when
    /// there is no link.
    internal(set) public var url: String?
    /// `true` when the SDK already opened `url` itself (http/https links with
    /// `PushEngageAutoHandleDeeplinkURL` on), so your app shouldn't open it again.
    internal(set) public var urlOpenedBySdk: Bool

    public init(actionID: String?,
                actionType: ActionType,
                url: String?,
                urlOpenedBySdk: Bool) {
        self.actionID = actionID
        self.actionType = actionType
        self.url = url
        self.urlOpenedBySdk = urlOpenedBySdk
        super.init()
    }

    public convenience init(actionID: String?,
                            actionType: ActionType) {
        self.init(actionID: actionID, actionType: actionType, url: nil, urlOpenedBySdk: false)
    }
}

@available(*, deprecated, renamed: "PENotificationAction")
public typealias PEnotificationAction = PENotificationAction
