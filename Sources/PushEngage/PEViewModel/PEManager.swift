//
//  PEViewModel.swift
//  PushEngage
//
//  Created by Abhishek on 02/04/21.
//

import Foundation
import UserNotifications
import UIKit
import PushEngageExtension

protocol DeviceManagerType {
    func getDeviceToken() -> String
    func setDeviceToken(token: String)
    func getDeviceHash() -> String
    func registerDeviceToServer(with deviceToken: Data)
    func setEnvironment(_ environment: PEEnvironment)
    func setPlatform(_ platform: String)
    func setWrapperVersion(_ wrapperVersion: String)
}

protocol SubscriberManagerType {
    func getSubscriberId(completion: @escaping (_ response: String?) -> Void)
    func getSubscriberHash() -> String
    func checkSubscriber(completionHandler: ((_ response: CheckSubscriberData?, _ error: PEError?) -> Void)?)
    func getSubscriberDetails(for fields: [String]?,
                              completionHandler: ((_ response: SubscriberDetailsData?, _ error: PEError?) -> Void)?)
    func getSubscriptionStatus(completionHandler: ((_ isSubscribed: Bool, _ error: PEError?) -> Void)?)
    func getSubscriptionNotificationStatus(completionHandler: ((_ canReceiveNotifications: Bool, _ error: PEError?) -> Void)?)
    func unsubscribe(completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func subscribe(completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
}

protocol AppInfoManagerType {
    func getAppId() -> Int?
    func setAppId(key: String)
    func onClickRedirect(to launchURL: String?)
}

protocol NotificationManagerType {
    var notificationPermissionStatus: NotificationServiceType { get }
    func setBadgeCount(count: Int)
    func setLoggingEnabled(_ enabled: Bool)
    func handleNotificationPermission(completion: @escaping (_ response: Bool, _ error: Error?) -> Void)
    func setInitialInfo(for application: UIApplication, with launchOptions: [UIApplication.LaunchOptionsKey: Any]?)
    func getNotificationPermissionStatus() -> PermissionStatus
    func update(notificationType: Int)
    func setNotificationPermissionStatus(status: PermissionStatus)
    func setNotificationOpenHandler(block: PENotificationOpenHandler?)
    func setNotificationWillShowInForegroundHandler(block: PENotificationWillShowInForeground?)
    func receivedNotification(with userInfo: [AnyHashable: Any], isOpened: Bool)
    func handleWillPresentNotificationInForeground(with payLoad: [AnyHashable: Any],
                                                   completionHandler: @escaping PENotificationDisplayNotification)
    @available(iOS 10.0, *)
    func processiOS10Open(response: UNNotificationResponse)
    func receivedRemoteNotification(application: UIApplication,
                                   userInfo: [AnyHashable: Any],
                                   completionHandler: ((UIBackgroundFetchResult) -> Void)?) -> Bool
    func setbackGroundSilentPushHandler(block: PESilentPushBackgroundHandler?)
    func willPresentNotification(center: UNUserNotificationCenter, notification: UNNotification, completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
}

protocol AttributeManagerType {
    func set(attributes: Parameters, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func add(attributes: Parameters, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func getAttribute(completionHandler: @escaping(_ info: [String: Any]?, _ error: PEError?) -> Void)
    func deleteAttribute(values: [String],
                         completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func addProfile(for id: String, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
}

protocol SegmentManagerType {
    func update(segments: [String], with action: SegmentActions,
                completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func add(dynamic segments: [[String: Any]],
             completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func updateHashArray(for segmentId: Int,
                         completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
}

protocol CampaignManagerType {
    func automatedNotification(status: TriggerStatusType,
                       completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
    func sendTriggerEvent(trigger: TriggerCampaign, completionHandler: ((_ response: Bool,
                                                                         _ error: PEError?) -> Void)?)
    func addAlert(triggerAlert: TriggerAlert, completionHandler: ((_ response: Bool,
                                                                   _ error: PEError?) -> Void)?)
}

protocol GoalManagerType {
    func sendGoal(goal: Goal, completionHandler: ((_ response: Bool,
                                                   _ error: PEError?) -> Void)?)
}

protocol SwizzleManagerType {
    func updateSwizzledStatus(with status: Bool)
}

protocol EventManagerType {
    func trackEvent(name: String,
                    properties: Parameters?,
                    profileId: String?,
                    provider: String?,
                    eventType: String?,
                    completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
}

protocol IAMTriggerManagerType {
    func triggerEvent(name: String,
                     parameters: [String: Any]?,
                     completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?)
}

protocol PEManagerType: DeviceManagerType,
                        SubscriberManagerType,
                        AppInfoManagerType,
                        NotificationManagerType,
                        AttributeManagerType,
                        SegmentManagerType,
                        CampaignManagerType,
                        SwizzleManagerType,
                        GoalManagerType,
                        EventManagerType,
                        IAMTriggerManagerType,
                        IAMCustomActionDelegate {}

final class PEManager: PEManagerType {
    
    // MARK: - private variables
    private var applicationService: ApplicationServiceType
    private let notificationService: NotificationServiceType
    private let subscriberService: SubscriberServiceType
    private var userDefaultsService: UserDefaultsType
    private let notificationLifeCycleService: NotificationLifeCycleServiceType
    private let triggerCampaignService: TriggerCampaignManagerType
    private var application: UIApplication?
    private var launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    private var lastNotificationPayload: [AnyHashable: Any]?
    private var lastNonActiveNotificationReceivedId: String?
    private var lastNotificationIdFromAction: String?
    private var unprocessedNotification: [PENotificationOpenResult]?
    private var silentPushNotificationHandler: PESilentPushBackgroundHandler?
    private var silentCompletionTask: PEBackgroundTaskCompletionBlock?
    private var timer: Timer?
    private static var notificationWillShowInForeground: PENotificationWillShowInForeground?
    private static var notificationOpenHandler: PENotificationOpenHandler?
    private let disposeBag = DisposeBag()
    
    /// Handler for custom in-app message actions
    var customActionHandler: PEIAMCustomActionHandler?

    /// Whether the SDK opens http/https links itself (`PushEngageAutoHandleDeeplinkURL`).
    /// Replaceable so tests can cover both cases.
    var autoHandleDeeplinkURL: () -> Bool = { Utility.autoHandleDeeplinkURL }

    /// Opens a link the SDK handles itself. Replaceable so tests don't open anything.
    lazy var openLink: (String?) -> Void = { [weak self] in self?.onClickRedirect(to: $0) }
    
    var notificationPermissionStatus: NotificationServiceType {
        return notificationService
    }
    
    init(applicationService: ApplicationServiceType,
         notificationService: NotificationServiceType,
         subscriberService: SubscriberServiceType,
         userDefaultService: UserDefaultsType,
         notificationLifeCycleService: NotificationLifeCycleServiceType,
         triggerCamapaiginService: TriggerCampaignManagerType) {
        self.applicationService = applicationService
        self.notificationService = notificationService
        self.subscriberService = subscriberService
        self.userDefaultsService = userDefaultService
        self.notificationLifeCycleService = notificationLifeCycleService
        self.triggerCampaignService = triggerCamapaiginService
        self.userDefaultsService.isSdkLoggingEnabled = PELogger.isLoggingEnable
        self.applicationService.notifydelegate = self
        self.setupBindings()
        self.addObservers()
    }

    func setLoggingEnabled(_ enabled: Bool) {
        PELogger.isLoggingEnable = enabled
        userDefaultsService.isSdkLoggingEnabled = enabled
    }
    
    // MARK: - private func

    private func addObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(smartResubscriber),
                                               name: UIApplication.didEnterBackgroundNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(retrySiteSyncIfFailedFirstTime),
                                               name: UIApplication.willEnterForegroundNotification,
                                               object: nil)
    }
    
    private func removeObservers() {
        NotificationCenter.default.removeObserver(self,
                                                  name: UIApplication.didEnterBackgroundNotification,
                                                  object: nil)
        NotificationCenter.default.removeObserver(self,
                                                  name: UIApplication.willEnterForegroundNotification,
                                                  object: nil)
    }
        
    /// Does weekly subscriber sync
    /// - Parameters:
    ///     - backgroundHandler: Background operation handler
    ///     - currentData: Current device date
    private func weeklySyncOperation(backgroundHandler: BackgroundTaskExpirationHandler?,
                                     currentData: Date) {
        let dispatchGroup = DispatchGroup()
        guard let siteKey = userDefaultsService.siteKey else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "site key is not available")
            backgroundHandler?.end()
            return
        }
        dispatchGroup.enter()
        
        subscriberService.syncSiteInfo(for: siteKey) { _, _ in
            dispatchGroup.leave()
        }
        
        DispatchQueue.main.async { [weak self] in
            self?.application?.registerForRemoteNotifications()
        }
        
        _ = dispatchGroup.wait(timeout: DispatchTime.now() + NetworkConstants.requestTimeout)
    
        let siteStatus = SiteStatus(rawValue: userDefaultsService.siteStatus)
        if siteStatus != .active {
            backgroundHandler?.end()
            return
        }
        
        let shouldDeleteSubscriberOnDisable = shouldDeleteSubscriberNotificationDisable(backgroundHandler: backgroundHandler,
            now: currentData)
        if shouldDeleteSubscriberOnDisable {
            self.updateSubscriberAction(backgroundHandler: backgroundHandler, now: currentData)
        } else {
            PELogger.error(className: String(describing: PEManager.self),
                              message: "Subscriber was not available so it is added so "
                                       + "not needed to update subscriber.")
        }
    }
    
    private func shouldDeleteSubscriberNotificationDisable(backgroundHandler: BackgroundTaskExpirationHandler?,
                                                     now: Date) -> Bool {
        var continueFlag = false
        let dispatchGroup = DispatchGroup()
        dispatchGroup.enter()
        
        // Only update subscriber status if:
        // 1. isDeleteSubscriberOnDisable is true AND
        // 2. Notification permission is not granted
        let shouldRemoveSubscriber = userDefaultsService.isDeleteSubscriberOnDisable == true && 
                                   userDefaultsService.notificationPermissionState != .granted
        
        if shouldRemoveSubscriber {
            let status = 1 // Set to 1 (unsubscribed) when conditions are met
            subscriberService.updateSubscriberStatus(status: status) { [weak self] _, error in
                if case .invalidStatusCode(_, let code) = error, code == 404 {
                    self?.userDefaultsService.isManuallyUnsubscribed = false
                    self?.userDefaultsService.isSubscriberDeleted = false
                    self?.subscriberService.retryAddSubscriberProcess(completion: { _ in
                        backgroundHandler?.end()
                    })
                    continueFlag = false
                } else {
                    // Successfully unsubscribed due to notification settings - update flags
                    // Clear manual unsubscription flag since this is automatic unsubscription
                    self?.userDefaultsService.isManuallyUnsubscribed = false
                    self?.userDefaultsService.isSubscriberDeleted = true
                    continueFlag = true
                }
                dispatchGroup.leave()
            }
        } else {
            continueFlag = true
            dispatchGroup.leave()
        }
        _ = dispatchGroup.wait(timeout: DispatchTime.now() + NetworkConstants.requestTimeout)
        return continueFlag
    }
    
    private func updateSubscriberAction(backgroundHandler: BackgroundTaskExpirationHandler?,
                                        now: Date) {
        subscriberService.updateSubscriber { [weak self] _, error in
            PELogger.debug(className: String(describing: PEManager.self),
                           message: error == nil ? "successfully updated subsciber."
                           : "failed to update subscriber.")
            self?.userDefaultsService.lastSmartSubscribeDate = now
            backgroundHandler?.end()
        }
    }
    
    // MARK: - Smart Re-subscribe SEL.
    
    @objc private func smartResubscriber() {

        DispatchQueue.global(qos: .background).async { [weak self] in
            let currentDate = Date()
            if self?.userDefaultsService.istriedFirstTime == false {
                PELogger.debug(className: String(describing: PEManager.self),
                               message: "As first try is not done so no need to do smart-resusbcribe")
                return
            }
            BackgroundTaskExpirationHandler.run { [weak self] backgroundHandler in
                let lastResubDate = self?.userDefaultsService.lastSmartSubscribeDate
                if lastResubDate == nil || (lastResubDate != nil && currentDate.days(from: lastResubDate!) >= 7) {
                    self?.weeklySyncOperation(backgroundHandler: backgroundHandler, currentData: currentDate)
                } else {
                    PELogger.debug(className: String(describing: PEManager.self),
                                   message: "Weekly subscriber is"
                                  + " not called because this is day ->"
                                  + " \(lastResubDate != nil ? "\(currentDate.days(from: lastResubDate!))" : "not valid")"
                                  + " after last update.")
                    backgroundHandler?.end()
                }
            }
        }
    }
    
    /// Retry site sync if failed the first time
    @objc private func retrySiteSyncIfFailedFirstTime() {
        if userDefaultsService.istriedFirstTime
          && !userDefaultsService.deviceToken.isEmpty
          && userDefaultsService.getObject(for: SyncAPIData.self,
                                          key: UserDefaultConstant.pushEngageSyncApi) == nil {
            guard let siteKey = userDefaultsService.siteKey else {
                return
            }
            subscriberService.syncSiteInfo(for: siteKey) { _, error in
                if error != nil {
                    PELogger.debug(className: String(describing: PEManager.self),
                                   message: error?.localizedDescription ?? "")
                }
            }
        } else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "retryForSiteSyncIfFailedforFirstTime not needed")
        }
    }
    
    /// Determine notification subscriber changes
    /// - Parameters:
    ///     - status: Notification permission status
    private func determineNotificationSubscriberChanges(status: PermissionStatus) {
        
        let previousStatus = userDefaultsService.notificationPermissionState
        userDefaultsService.notificationPermissionState = status
        if userDefaultsService.notificationPermissionState == .notYetRequested {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Permission not determined so" +
                                    "Notification permission alert will prompt.")
            return
        }
        
        if userDefaultsService.notificationPermissionState == .granted,
            userDefaultsService.isSubscriberDeleted,
            !userDefaultsService.isManuallyUnsubscribed {
            if !userDefaultsService.subscriberHash.isEmpty {
                subscriberService.updateSettingPermission(status: status)
                return
            }
            subscriberService.retryAddSubscriberProcess { error in
                if error != nil {
                    PELogger.error(className: String(describing: PEManager.self),
                                   message: "failed to add subscriber")
                }
            }
            return
        }
         
        if previousStatus != userDefaultsService.notificationPermissionState {
            if userDefaultsService.ispermissionAlerted == true {
                subscriberService.updateSettingPermission(status: status)
            } else {
                PELogger.debug(className: String(describing: PEManager.self),
                               message: "Alert hasn't prompted.")
            }
        }
    }
    
    private func setupBindings() {
        notificationService
            .notificationPermissionStatus.subscribe { [weak self] (status) in
            PELogger.info(className: String(describing: PEManager.self), message: status.rawValue)
            self?.determineNotificationSubscriberChanges(status: status)
        }.disposed(by: disposeBag)
    }
    
    func setEnvironment(_ environment: PEEnvironment) {
        userDefaultsService.environment = environment
    }

    /// Stores the wrapper-flavor string for the SDK User-Agent. Wrappers
    /// (Flutter, React Native, etc.) call this during their own init. Empty
    /// string clears the stored value; UA composition then falls back to
    /// the native `PEPlatform.iOS` flavor.
    func setPlatform(_ platform: String) {
        if platform.isEmpty {
            userDefaultsService.platform = nil
        } else {
            userDefaultsService.platform = platform
        }
    }

    /// Stores the wrapper-plugin version for the SDK User-Agent. Empty
    /// string clears the stored value; UA composition then omits the
    /// wrapper-version slot entirely.
    func setWrapperVersion(_ wrapperVersion: String) {
        if wrapperVersion.isEmpty {
            userDefaultsService.wrapperVersion = nil
        } else {
            userDefaultsService.wrapperVersion = wrapperVersion
        }
    }

    func setBadgeCount(count: Int) {
        userDefaultsService.badgeCount = count
        if #available(iOS 16, *) {
            UNUserNotificationCenter.current().setBadgeCount(count)
        } else {
            if Thread.isMainThread {
                UIApplication.shared.applicationIconBadgeNumber = count
            } else {
                DispatchQueue.main.async {
                    UIApplication.shared.applicationIconBadgeNumber = count
                }
            }
        }
    }
    
    func getDeviceToken() -> String {
        return userDefaultsService.deviceToken
    }
    
    func setDeviceToken(token: String) {
        userDefaultsService.deviceToken = token
    }
    
    func getSubscriberId(completion: @escaping (_ response: String?) -> Void) {
        self.getSubscriptionStatus { isSubscribed, error in
            if error != nil {
                completion(nil)
                return
            }
            if isSubscribed && !self.userDefaultsService.subscriberHash.isEmpty {
                completion(self.userDefaultsService.subscriberHash)
                return
            }
            completion(nil)
        }
    }
    
    func getSubscriberHash() -> String {
        return userDefaultsService.subscriberHash
    }
    
    func getAppId() -> Int? {
        return userDefaultsService.appId
    }
    
    var inAppSiteReset: () -> Void = { IAMController.shared.resetForAppIdChange() }
    var inAppAppOpenOrSync: () -> Void = { IAMController.shared.handleAppOpenOrSync() }

    func setAppId(key: String) {
        let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousKey = (userDefaultsService.siteKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let appIdChanged = !previousKey.isEmpty && !newKey.isEmpty && previousKey != newKey

        if appIdChanged {
            unsubscribeFromPreviousSite()
        }
        userDefaultsService.siteKey = key
        if appIdChanged {
            clearPreviousSiteData()
            PELogger.info(className: String(describing: PEManager.self),
                          message: "App ID changed: the previous site's subscriber was unsubscribed there "
                              + "and its data cleared on this device.")
        }

        // IAM needs only the App ID (site_key) to fetch campaigns — not a push
        // subscription — so configure and kick the IAM sync here, decoupled
        // from the notification permission/subscribe flow.
        IAMConfiguration.shared.siteKey = key
        IAMConfiguration.shared.environment = userDefaultsService.environment
        // App-open aware kick: wrappers call setAppId after the app is already
        // active, where the didBecomeActive observer can never fire — this runs
        // app-open (sync + auto-trigger display) directly in that case, and
        // plain-syncs otherwise (the observer handles display moments later).
        inAppAppOpenOrSync()

        if appIdChanged {
            registerOnNewSiteIfPossible()
        }
    }

    private func unsubscribeFromPreviousSite() {
        guard !userDefaultsService.subscriberHash.isEmpty, !userDefaultsService.isSubscriberDeleted else { return }
        subscriberService.updateSubscriberStatus(status: 1) { response, error in
            if !response {
                PELogger.error(className: String(describing: PEManager.self),
                               message: "Unsubscribing the previous App ID's subscriber failed: "
                                   + (error?.errorDescription ?? "unknown error"))
            }
        }
    }

    private func clearPreviousSiteData() {
        // Not `subscriberHash = ""`: that write is ignored once a hash is stored, which left
        // the previous site's subscriber on the device after an App ID change.
        userDefaultsService.removeSubscriberHash()
        userDefaultsService.removeObject(for: UserDefaultConstant.pushEngageSyncApi)
        userDefaultsService.isSubscriberDeleted = false
        userDefaultsService.isManuallyUnsubscribed = false
        userDefaultsService.istriedFirstTime = false
        userDefaultsService.lastSmartSubscribeDate = nil
        userDefaultsService.clearSubscriberFields()
        inAppSiteReset()
    }

    private func registerOnNewSiteIfPossible() {
        guard !userDefaultsService.deviceToken.isEmpty,
              userDefaultsService.notificationPermissionState == .granted else { return }
        subscriberService.retryAddSubscriberProcess { [weak self] error in
            if let error = error {
                PELogger.error(className: String(describing: PEManager.self),
                               message: "Registering with the new App ID failed: \(error.errorDescription ?? "")")
                return
            }
            guard let self = self, !self.userDefaultsService.subscriberHash.isEmpty else { return }
            self.subscriberService.updateSubscriberStatus(status: 0) { response, error in
                if !response {
                    PELogger.error(className: String(describing: PEManager.self),
                                   message: "Marking the subscriber active on the new App ID failed: "
                                       + (error?.errorDescription ?? "unknown error"))
                }
            }
        }
    }

    func handleNotificationPermission(completion: @escaping (_ response: Bool, _ error: Error?) -> Void) {
        guard let application = application else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "application is not available...")
            completion(false, PEError.siteKeyNotAvailable)
            return
        }
        notificationService
        .handleNotificationPermission(for: application) { response, error in
            completion(response, error)
        }
    }
    
    func setInitialInfo(for application: UIApplication,
                       with launchOptions: [UIApplication.LaunchOptionsKey: Any]?) {
        self.application = application
        self.launchOptions = launchOptions

        // Keep the IAM runtime configuration current (the App ID may have been
        // persisted on a previous launch, before this process ever called
        // setAppId).
        IAMConfiguration.shared.siteKey = userDefaultsService.siteKey
        IAMConfiguration.shared.environment = userDefaultsService.environment

        // Registered from here rather than from IAMController's initialiser: this is the
        // only entry point hosts call from didFinishLaunching, and BGTaskScheduler raises
        // if a launch handler is registered after it returns.
        IAMController.shared.registerBackgroundRefresh()

        // Initialize and sync in-app messages during SDK initialization.
        // App-open aware (see setAppId): displays on app open even when the SDK
        // is configured after the app became active (React Native / Flutter).
        IAMController.shared.handleAppOpenOrSync()
    }
    
    static func webLink(from candidate: String) -> String? {
        let lowercased = candidate.lowercased()
        for scheme in [NetworkConstants.https, NetworkConstants.http] where lowercased.hasPrefix(scheme) {
            return scheme + candidate.dropFirst(scheme.count)
        }
        return nil
    }

    func onClickRedirect(to launchURL: String?) {
        if let launchURL = launchURL, let link = Self.webLink(from: launchURL) {
            let url = URL(string: link)
            if #available(iOS 10.0, *) {
                Utility.inAppPermissionStatus ? Utility.loadWKWebView(with: url)
                    : Utility.loadWithSafari(url: url)
            } else {
                Utility.loadWKWebView(with: url)
            }
        } else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "invalid URL..")
        }
    }
    
    // Result is discardable result.
    /// prerequesite check for the api calls to happen for the developers
    /// - Parameter block: after prevalidation success case block will be called.
    @discardableResult
    private func prerequesiteNetworkCallCheck(block: () -> Void) -> PEError? {
        let siteStatus = SiteStatus(rawValue: userDefaultsService.siteStatus)
        let permissionStatus = userDefaultsService.notificationPermissionState
        let subscriberDeletedStatus = userDefaultsService.isSubscriberDeleted
        if case .active = siteStatus,
           permissionStatus == .granted || permissionStatus == .denied,
           subscriberDeletedStatus == false {
            block()
            return nil
        } else {
            return siteStatus != .active ? .siteStatusNotActive : .subscriberNotAvailable
        }
    }
    
    func getDeviceHash() -> String {
        return userDefaultsService.subscriberHash
    }
    
    func getNotificationPermissionStatus() -> PermissionStatus {
        return userDefaultsService.notificationPermissionState
    }
    
    func setNotificationPermissionStatus(status: PermissionStatus) {
        userDefaultsService.notificationPermissionState = status
    }
    
    
    // MARK: - add Subscriber Attributes
    
    func set(attributes: Parameters, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.setSubscriberAttributes(attributes: attributes, completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    func add(attributes: Parameters, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.addSubscriberAttributes(attributes: attributes, completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - get-subscriber-attributes
    func getAttribute(completionHandler: @escaping(_ info: [String: Any]?, _ error: PEError?) -> Void) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.getAttribute(completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler(nil, error)
        }
    }
    
    // MARK: - trackEvent

    /// Sends a custom analytics event to the backend. Validation rules mirror
    /// the Android contract:
    /// - `name` must be non-empty
    /// - `properties` keys must be non-blank
    /// - `properties` values must be `String`, `NSNumber`, or `Bool` —
    ///   collections, dictionaries, dates, and other types are rejected
    ///   client-side so callers learn about the problem immediately rather
    ///   than receiving a server 4xx.
    /// - `provider` defaults to `"PushEngage"` when nil
    /// - `eventType` defaults to `"PushEngage.CustomEvent"` when nil
    func trackEvent(name: String,
                    properties: Parameters?,
                    profileId: String?,
                    provider: String?,
                    eventType: String?,
                    completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {

        if name.isEmpty {
            completionHandler?(false, PEError.custom("Event name is required"))
            return
        }

        if let validationError = validateTrackEventProperties(properties) {
            completionHandler?(false, validationError)
            return
        }

        // appId resolves once syncSiteInfo has returned. If trackEvent fires
        // before that (e.g., on a fresh install), we'd otherwise send
        // `site_id: 0` and silently 4xx server-side. Reject locally.
        guard userDefaultsService.appId != nil else {
            completionHandler?(false, PEError.siteKeyNotAvailable)
            return
        }

        let error = prerequesiteNetworkCallCheck {
            // Validator already accepted each value as String / Number / Bool,
            // so `TrackEventValue.from` should always succeed here. If anything
            // ever slips through, drop the entry rather than crashing.
            let typedData: [String: TrackEventValue] = (properties ?? [:])
                .compactMapValues { TrackEventValue.from($0) }
            let request = TrackEventRequest(
                siteId: userDefaultsService.appId ?? 0,
                deviceTokenHash: userDefaultsService.subscriberHash,
                eventName: name,
                provider: provider ?? TrackEventRequest.defaultProvider,
                eventType: eventType ?? TrackEventRequest.defaultEventType,
                profileId: profileId,
                data: typedData
            )
            subscriberService.trackEvent(request: request, completionHandler: completionHandler)
        }

        if error != nil {
            completionHandler?(false, error)
        }
    }

    /// Validates `properties` against the same rules Android's
    /// `PEManager.validateEventData` enforces: keys must be non-blank, values
    /// must be `String` / `NSNumber` / `Bool`. Returns a descriptive `PEError`
    /// when invalid, `nil` when the dictionary is acceptable (including nil).
    private func validateTrackEventProperties(_ properties: Parameters?) -> PEError? {
        guard let properties else { return nil }
        for (key, value) in properties {
            if key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return PEError.custom("TrackEvent properties keys must be non-blank")
            }
            if value is String { continue }
            if value is Bool { continue }
            if let number = value as? NSNumber {
                let typeName = String(cString: number.objCType)
                // CFBoolean bridges to NSNumber with objCType "c" — already handled by Bool branch.
                // Allow integer, float, double types; reject everything else.
                switch typeName {
                case "c", "C", "s", "S", "i", "I", "l", "L", "q", "Q", "f", "d":
                    continue
                default:
                    return PEError.custom("TrackEvent property '\(key)' has unsupported numeric type \(typeName); only String, Number, and Boolean are allowed")
                }
            }
            let typeName = String(describing: type(of: value))
            return PEError.custom("TrackEvent property '\(key)' has unsupported type \(typeName); only String, Number, and Boolean are allowed")
        }
        return nil
    }

    // MARK: - add-profile-id

    func addProfile(for id: String, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        
        let error = prerequesiteNetworkCallCheck {
            subscriberService.addProfile(id: id, completionHandler: completionHandler)
        }
        
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - delete Attributes
    func deleteAttribute(values: [String],
                         completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.deleteAttribute(with: values, completionHandler: completionHandler)
        }
        
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - update segments
    func update(segments: [String], with action: SegmentActions,
                completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.update(segments: segments,
                                     action: action,
                                     completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - add dynamic segments
    func add(dynamic segments: [[String: Any]],
             completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.update(dynamic: segments,
                                     completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - update segment hash Array
    func updateHashArray(for segmentId: Int,
                         completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.segmentHashArray(for: segmentId, completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - get subscriber details
   func getSubscriberDetails(for fields: [String]?,
                             completionHandler: ((_ response: SubscriberDetailsData?, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.getSubscriber(for: fields, completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(nil, error)
        }
    }
    
    // MARK: - get subscription status
    func getSubscriptionStatus(completionHandler: ((_ isSubscribed: Bool, _ error: PEError?) -> Void)?) {
        let siteStatus = SiteStatus(rawValue: userDefaultsService.siteStatus)
        let permissionStatus = userDefaultsService.notificationPermissionState
        let isManuallyUnsubscribed = userDefaultsService.isManuallyUnsubscribed
        let isSubscriberDeleted = userDefaultsService.isSubscriberDeleted
        let subscriberHash = userDefaultsService.subscriberHash
        
        if siteStatus != .active {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - site not active")
            completionHandler?(false, .siteStatusNotActive)
            return
        }
        
        if isManuallyUnsubscribed {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - manually unsubscribed")
            completionHandler?(false, nil)
            return
        }
        
        if subscriberHash.isEmpty {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - no subscriber hash, not subscribed yet")
            completionHandler?(false, nil)
            return
        }
        
        if permissionStatus == .notYetRequested {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - permission not requested, not subscribed")
            completionHandler?(false, .permissionNotDetermined)
            return
        }
        
        if !isSubscriberDeleted && permissionStatus == .granted {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - local data indicates subscribed, returning true")
            completionHandler?(true, nil)
            return
        }
        
        subscriberService.getSubscriber(for: ["has_unsubscribed", "notification_disabled"]) { response, error in
            if let error = error {
                PELogger.error(className: String(describing: PEManager.self),
                               message: "getSubscriptionStatus - API call failed: \(error.localizedDescription)")
                completionHandler?(false, error)
                return
            }
            
            guard let subscriberData = response else {
                completionHandler?(false, .parsingError)
                return
            }
            
            let hasUnsubscribed = subscriberData.rawFields["has_unsubscribed"] as? Int ?? 0
            let notificationDisabled = subscriberData.rawFields["notification_disabled"] as? Int ?? 0
            let isSubscribed = hasUnsubscribed == 0 && notificationDisabled == 0

            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionStatus - hasUnsubscribed: \(hasUnsubscribed), notificationDisabled: \(notificationDisabled), result: isSubscribed: \(isSubscribed)")
            completionHandler?(isSubscribed, nil)
        }
    }
    
    // MARK: - get subscription notification status
    func getSubscriptionNotificationStatus(completionHandler: ((_ canReceiveNotifications: Bool, _ error: PEError?) -> Void)?) {
        
        // First check subscription status
        getSubscriptionStatus { [weak self] isSubscribed, error in
            if let error = error {
                PELogger.error(className: String(describing: PEManager.self),
                               message: "getSubscriptionNotificationStatus - subscription check failed: \(error.localizedDescription)")
                completionHandler?(false, error)
                return
            }
            
            // If not subscribed, user cannot receive notifications
            guard isSubscribed else {
                PELogger.debug(className: String(describing: PEManager.self),
                               message: "getSubscriptionNotificationStatus - user not subscribed, cannot receive notifications")
                completionHandler?(false, nil)
                return
            }
            
            // Check notification permission status
            let permissionStatus = self?.getNotificationPermissionStatus() ?? .notYetRequested
            let hasNotificationPermission = permissionStatus == .granted
            
            // User can receive notifications only if subscribed AND has permission
            let canReceiveNotifications = isSubscribed && hasNotificationPermission
            
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "getSubscriptionNotificationStatus - isSubscribed: \(isSubscribed), permissionStatus: \(permissionStatus.rawValue), canReceiveNotifications: \(canReceiveNotifications)")
            
            completionHandler?(canReceiveNotifications, nil)
        }
    }
    
    func checkSubscriber(completionHandler: ((_ response: CheckSubscriberData?, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.checkSubscriber(completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(nil, error)
        }
    }
    
    func sendGoal(goal: Goal, completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.sendGoal(goal: goal, completionHandler: completionHandler)
        }
        
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - Trigger Campaign
    func automatedNotification(status: TriggerStatusType,
                               completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.automatedNotification(status: status,
                                                    completionHandler: completionHandler)
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    func sendTriggerEvent(trigger: TriggerCampaign,
                          completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            triggerCampaignService.sendTriggerEvent(trigger: trigger, completion: completionHandler)
        }
        
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    func addAlert(triggerAlert: TriggerAlert,
                  completionHandler: ((_ response: Bool,
                                       _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            triggerCampaignService.addAlert(triggerAlert: triggerAlert, completionHandler: completionHandler)
        }
        
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    // MARK: - Subscriber Status
    func unsubscribe(completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let error = prerequesiteNetworkCallCheck {
            subscriberService.updateSubscriberStatus(status: 1) { [weak self] response, error in
                if response {
                    // Mark as manually unsubscribed to prevent automatic re-subscription
                    self?.userDefaultsService.isManuallyUnsubscribed = true
                    self?.userDefaultsService.isSubscriberDeleted = true
                    // identify/logout cache is owned by the current subscriber
                    // identity — wipe it so a future re-subscribe starts clean
                    // and doesn't short-circuit identify against a previous
                    // subscriber's cached values.
                    self?.userDefaultsService.clearSubscriberFields()
                }
                completionHandler?(response, error)
            }
        }
        if error != nil {
            completionHandler?(false, error)
        }
    }
    
    func subscribe(completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        let permissionStatus = userDefaultsService.notificationPermissionState
        let subscriberHash = userDefaultsService.subscriberHash
        
        // If notification permission is granted AND we have subscriber data, call update
        if permissionStatus == .granted && !subscriberHash.isEmpty {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Permission granted and subscriber data exists - calling updateSubscriberStatus(status: 0)")
            
            subscriberService.updateSubscriberStatus(status: 0) { [weak self] response, error in
                if case .invalidStatusCode(_, let code) = error, code == 404 {
                    self?.userDefaultsService.isManuallyUnsubscribed = false
                    self?.subscriberService.retryAddSubscriberProcess(completion: { error in
                        if let error = error {
                            PELogger.error(className: String(describing: PEManager.self),
                                           message: "Retrying to add subscriber failed: \(error)")
                            completionHandler?(false, error)
                            return
                        }
                        completionHandler?(response, error)
                    })
                } else if response {
                    // Clear flags after successful subscription
                    self?.userDefaultsService.isManuallyUnsubscribed = false
                    self?.userDefaultsService.isSubscriberDeleted = false
                    PELogger.debug(className: String(describing: PEManager.self),
                                   message: "Manual subscription successful via update")
                    completionHandler?(response, error)
                }
            }
        } else {
            guard permissionStatus != .denied else {
                completionHandler?(false, .permissionNotGranted)
                return
            }
            guard permissionStatus == .notYetRequested else {
                completionHandler?(false, .permissionNotDetermined)
                return
            }
            // Go through notification permission request flow
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Permission not granted or no subscriber data - requesting notification permission. Permission: \(permissionStatus.rawValue), hasSubscriberHash: \(!subscriberHash.isEmpty)")
            
            handleNotificationPermission { permissionGranted, error in
                if let error = error {
                    completionHandler?(false, error as? PEError ?? .permissionNotDetermined)
                    return
                }
                
                completionHandler?(permissionGranted, .permissionNotGranted)
            }
        }
    }
    
    deinit {
        disposeBag.disposedValue()
        Self.notificationOpenHandler = nil
        Self.notificationWillShowInForeground = nil
        self.removeObservers()
    }
    
    // MARK: - IAMCustomActionDelegate
    
    func handleCustomAction(actionId: String, parameters: [String: String]) {
        customActionHandler?(actionId, parameters)
    }

}

// MARK: - Swizzling and manually setup methods.

extension PEManager {
    
    func registerDeviceToServer(with deviceToken: Data) {
        applicationService.registerDeviceToServer(with: deviceToken)
    }
    
    func receivedRemoteNotification(application: UIApplication,
                                   userInfo: [AnyHashable: Any],
                                   completionHandler: ((UIBackgroundFetchResult) -> Void)?) -> Bool {
        applicationService.receivedRemoteNotification(application: application,
                                                     userInfo: userInfo,
                                                     completionHandler: completionHandler)
    }
    
    func willPresentNotification(center: UNUserNotificationCenter, notification: UNNotification, completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        applicationService.willPresentNotification(center: center, notification: notification, completionHandler: completionHandler)
    }
    
    public func setNotificationOpenHandler(block: PENotificationOpenHandler?) {
        Self.notificationOpenHandler = block
        self.handleNotificationForUnprocessedEvent()
    }
    
    public func setNotificationWillShowInForegroundHandler(block: PENotificationWillShowInForeground?) {
        Self.notificationWillShowInForeground = block
    }
    
    public func receivedNotification(with userInfo: [AnyHashable: Any], isOpened: Bool) {
        receivedNotification(with: userInfo, isOpened: isOpened, actionIdentifier: nil)
    }

    /// `actionIdentifier` is the tapped `UNNotificationResponse.actionIdentifier`: the default
    /// action for a tap on the notification itself, or a button's identifier. It decides the
    /// tap's `actionType`, and it is also added to `additionalData` as `actionSelected`, which
    /// is documented and kept for existing apps.
    func receivedNotification(with payload: [AnyHashable: Any], isOpened: Bool,
                              actionIdentifier: String?) {
        let userInfo = actionIdentifier.map { Self.addingActionSelected($0, to: payload) } ?? payload
        guard Utility.isPEPayload(userInfo: userInfo) else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Notification is not pushengage payload")
            return
        }
        PELogger.debug(className: String(describing: PEManager.self), message: "\(isOpened)")
        self.lastNotificationPayload = userInfo
        if isOpened {
            let newNotifyId = Utility.checkForDuplicateProcess(infoDict: userInfo,
                                                            lastRecivedNotifyId: lastNonActiveNotificationReceivedId ?? "")
            if newNotifyId == PayloadConstants.duplicate {
                PELogger.debug(className: String(describing: PEManager.self), message: "duplicate notifications.")
                return
            }
            lastNonActiveNotificationReceivedId = newNotifyId
            // Only a button is .taken; a tap on the notification itself is .opened, as on Android.
            let isButton = actionIdentifier.map { $0 != UNNotificationDefaultActionIdentifier } ?? false
            handleNotificationOpened(userInfo, actionIdentifier: actionIdentifier,
                                     with: isButton ? .taken : .opened)
        }
    }
    
    /// The payload with `pe.ad.actionSelected` set to the tapped action, creating `pe.ad` when
    /// the sender sent none. A payload without `pe` is returned unchanged.
    static func addingActionSelected(_ actionIdentifier: String,
                                     to payload: [AnyHashable: Any]) -> [AnyHashable: Any] {
        guard var custom = payload[PayloadConstants.custom] as? [String: Any] else { return payload }
        var additionalData = custom[PayloadConstants.additionalData] as? [String: Any] ?? [:]
        additionalData[PayloadConstants.actionSelected] = actionIdentifier
        custom[PayloadConstants.additionalData] = additionalData
        var result = payload
        result[PayloadConstants.custom] = custom
        return result
    }

    public func handleWillPresentNotificationInForeground(with payLoad: [AnyHashable: Any],
                                                         completionHandler: @escaping PENotificationDisplayNotification) {
        if !Utility.isPEPayload(userInfo: payLoad) ||
            application?.applicationState == .background {
            return
        }
        
        let notification = PENotification(userInfo: payLoad)
        if notification.isSponsored == 1 {
            self.handleWillShowInForegoundHandler(for: notification) { _ in
                completionHandler(notification)
            }
        } else {
            self.handleWillShowInForegoundHandler(for: notification, with: completionHandler)
        }
    }
    
    private func handleWillShowInForegoundHandler(for notification: PENotification,
                                                 with completionHandler: @escaping PENotificationDisplayNotification) {
        
        notification.setCompletion(for: completionHandler)
        if Self.notificationWillShowInForeground != nil {
            notification.timeOutTimerSetup()
            notification.startTimeoutTimer()
            let block = notification.getCompletionBlock()
            Self.notificationWillShowInForeground?(notification, block)
        } else {
            completionHandler(notification)
        }
    }
    
    private func getUnprocessedOpenedNotification() -> [PENotificationOpenResult] {
        return unprocessedNotification ?? []
    }
    
    private func handleNotificationOpened(_ customDict: [AnyHashable: Any], actionIdentifier: String?,
                                          with actionType: ActionType) {
        let custom = customDict[userInfo: PayloadConstants.custom] as? [String: Any]
        let notifId = custom?[string: PayloadConstants.tag] ?? ""
        let appState = application?.applicationState == .active

        PELogger.debug(className: String(describing: PEManager.self),
                       message: "notification opened for id \(notifId) and appstate is \(appState)")
        
        self.lastNotificationPayload = customDict

        var actionId = actionIdentifier

        // The link of what was tapped, and whether the SDK opened it, for the open handler.
        var url: String?
        var urlOpenedBySdk = false

        if actionId == .defaultActionIdentifier {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "__DEFAULT_ACTION__")

            let deepLink = custom?[string: PayloadConstants.deeplinking]
            let launchURL = custom?[string: PayloadConstants.launchUrlKey]

            // An empty deep link counts as none, so the launch URL is used instead.
            url = [deepLink, launchURL].compactMap { $0 }.first { !$0.isEmpty }
            actionId = handleDeepLinkOrLaunchURL(url)
            urlOpenedBySdk = url != nil && actionId == nil
        } else if let id = actionId, id.contains("://") {
            // A button whose action is a link.
            url = id
        }

        let notification = PENotification(userInfo: lastNotificationPayload ?? [:])

        if autoHandleDeeplinkURL(), (notification.isSponsored == 0), let link = actionId, Self.webLink(from: link) != nil {
            self.openLink(link)
            actionId = nil
            urlOpenedBySdk = true
        }

        self.handleNotificationAction(for: actionType, actionId: actionId, tappedActionId: actionIdentifier,
                                      url: url, urlOpenedBySdk: urlOpenedBySdk)
    }

    private func handleDeepLinkOrLaunchURL(_ urlToHandle: String?) -> String? {
        let notification = PENotification(userInfo: lastNotificationPayload ?? [:])

        if autoHandleDeeplinkURL(), (notification.isSponsored == 0), let url = urlToHandle, Self.webLink(from: url) != nil {
            self.openLink(url)
            return nil
        } else {
            return urlToHandle
        }
    }
        
    /// `tappedActionId` is the tap's own action identifier. The button is matched on it, not on
    /// `actionId`: that is the link for a body tap and nil once the SDK opened a link, so a body
    /// tap could match a button whose ID equals its link, and a web-link button opened by the SDK
    /// was counted as a body click.
     private func handleNotificationAction(for actionType: ActionType, actionId: String?,
                                           tappedActionId: String?,
                                           url: String?, urlOpenedBySdk: Bool) {
        var clickedButton: String?
        let notification = PENotification(userInfo: lastNotificationPayload ?? [:])
        if actionType == .taken,
           let buttons = notification.actionButtons,
           let id = tappedActionId,
           notification.isSponsored == 0 {
            for (index, button) in buttons.enumerated()
                where button.id == id {
                clickedButton = "action\(index + 1)"
            }
        }
        notificationLifeCycleService.withRetrynotificationLifecycleUpdate(with: .clicked,
                                                                 deviceHash: userDefaultsService.subscriberHash,
                                                                 notificationId: notification.tag,
                                                                 actionid: clickedButton,
                                                                 completionHandler: nil)
        if notification.isSponsored == 1 {
            self.onClickRedirect(to: notification.launchURL)
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Sponsered Notification.")
            return
        }
        
        let actionCreated = PENotificationAction(actionID: actionId, actionType: actionType,
                                                 url: url, urlOpenedBySdk: urlOpenedBySdk)
        let notificationResult = PENotificationOpenResult(notification: notification,
                                                          notificationAction: actionCreated)
        if notification.tag == lastNotificationIdFromAction {
            return
        }
        lastNotificationIdFromAction = notification.tag
        if Self.notificationOpenHandler == nil {
            self.addUnprocessedNotification(result: notificationResult)
            return
        }
        Self.notificationOpenHandler?(notificationResult)
    }
    
    private func addUnprocessedNotification(result: PENotificationOpenResult) {
        if unprocessedNotification == nil {
            unprocessedNotification = []
        }
        unprocessedNotification?.append(result)
    }
    
    private func handleNotificationForUnprocessedEvent() {
        if Self.notificationOpenHandler == nil {
            return
        }
        for value in unprocessedNotification ?? [] {
            Self.notificationOpenHandler?(value)
        }
        unprocessedNotification = []
    }
    
    @available(iOS 10.0, *)
    func processiOS10Open(response: UNNotificationResponse) {
        if self.getAppId() == nil {
            return
        }
        
        if Utility.isDismissEvent(response: response) {
            PELogger.debug(className: String(describing: PushEngageUNUserNotificationCenter.self),
                           message: "Notification Dismissed by the subscriber.")
            return
        }
        
        self.receivedNotification(with: response.notification.request.content.userInfo, isOpened: true,
                                  actionIdentifier: response.actionIdentifier)
    }
}

// MARK: - LastNotificationSetDelagate
extension PEManager: LastNotificationSetDelegate {

    func silentRemoteNotificationRecivedNotification(with userInfo: [AnyHashable: Any], isOpened: Bool) {
        self.receivedNotification(with: userInfo, isOpened: true)
    }
    
    func setLast(notification infoDict: [AnyHashable: Any],
                 completionHandler: ((UIBackgroundFetchResult) -> Void)?) {
        self.lastNotificationPayload = infoDict
        let notification = PENotification(userInfo: infoDict)
        if notification.contentAvailable == 1
            && application?.applicationState == .background
            && !Utility.isNotifiyIsDisplayable(userInfo: infoDict) {
            if let block = completionHandler {
                setSilentNotificationTaskBlock(block)
                if silentPushNotificationHandler != nil {
                     timer = Timer.init(timeInterval: 29.0, target: self,
                                                   selector: #selector(completeTaskBacgroundSilentTask),
                                                   userInfo: nil, repeats: false)
                    startTimerForSilentPush()
                    let block = getSilentNotificationTaskBlock()
                    silentPushNotificationHandler?(notification, block)
                    silentCompletionTask = { result in
                        completionHandler?(result)
                    }
                } else {
                    completionHandler?(.noData)
                }
            }
        } else {
            completionHandler?(.noData)
        }
    }
}

extension PEManager {
    
    private func startTimerForSilentPush() {
        
        guard let unWrappedTimer = timer else {
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Timer for silent push is nil")
            return
        }
        RunLoop.current.add(unWrappedTimer, forMode: .common)
    }
    
    @objc private func completeTaskBacgroundSilentTask() {
        if silentCompletionTask != nil {
            silentCompletionTask?(.noData)
            silentCompletionTask = nil
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "As developer didn't set the completion(UIBackgroundFetchResult) auto release has done.")
        }
       resetTimer()
    }
    
    private func setSilentNotificationTaskBlock(_ completion: @escaping PEBackgroundTaskCompletionBlock) {
        self.silentCompletionTask = completion
    }
    
    private func getSilentNotificationTaskBlock() -> PEBackgroundTaskCompletionBlock? {
        let block = { [weak self] (result: UIBackgroundFetchResult) -> Void in
            self?.silentCompletionTask?(result)
            PELogger.debug(className: String(describing: PEManager.self),
                           message: "Developer provided the completion()")
            self?.resetTimer()
        }
        return block
    }
    
    private func resetTimer() {
        self.timer?.invalidate()
        self.timer = nil
    }
    
    func setbackGroundSilentPushHandler(block: PESilentPushBackgroundHandler?) {
        self.silentPushNotificationHandler = block
    }
}

// MARK: - iOS 9 version work around.

extension PEManager {
    func update(notificationType: Int) {
        
        PELogger.debug(className: String(describing: PEManager.self),
                       message: "For iOS version less then 9 is asked")
        self.notificationService.registerToApns(for: application)
        self.notificationService.onNotificationPromptResponse(notification: notificationType)
    }
    
    func updateSwizzledStatus(with status: Bool) {
        userDefaultsService.isSwizzled = status
    }
}

// MARK: - IAMTriggerManagerType

extension PEManager {
    func triggerEvent(name: String, 
                     parameters: [String: Any]?, 
                     completionHandler: ((_ response: Bool, _ error: PEError?) -> Void)?) {
        // A blank event name can only be a caller bug: it matches no campaign, so
        // without this the call reported success and the typo stayed silent. Same
        // message as trackEvent's guard above and as the Android SDK's, so every
        // platform reports this failure identically.
        if name.isEmpty {
            completionHandler?(false, PEError.custom("Event name is required"))
            return
        }
        IAMController.shared.processTrigger(name, parameters: parameters)
        completionHandler?(true, nil)
    }
}
