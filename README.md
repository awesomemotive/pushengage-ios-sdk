<p align="center">
  <a href="https://www.pushengage.com">
    <img src="https://assetscdn.pushengage.com/site_assets/img/pushengage-logo.png" width="300" alt="PushEngage"/>
  </a>
</p>

<p align="center">
  <strong>iOS Push Notification SDK</strong><br/>
  Add rich push notifications to your iOS app in minutes.
</p>

<p align="center">
  <a href="https://swift.org/package-manager/"><img src="https://img.shields.io/badge/SPM-compatible-brightgreen.svg?style=flat-square" alt="Swift Package Manager"/></a>
  <a href="#"><img src="https://img.shields.io/badge/platform-iOS%2015%2B-blue.svg?style=flat-square" alt="Platform"/></a>
  <a href="#"><img src="https://img.shields.io/badge/language-Swift%20%7C%20Objective--C-orange.svg?style=flat-square" alt="Language"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green.svg?style=flat-square" alt="License"/></a>
</p>

---

## Why PushEngage?

PushEngage is a complete push notification platform that supports **both web and mobile** from a single dashboard. Unlike Firebase Cloud Messaging alone, PushEngage gives you a full marketing toolkit on top of reliable delivery: audience segmentation, automated drip campaigns, A/B testing, analytics, and a no-code campaign builder that non-technical marketers can use.

**Key features of the iOS SDK:**

- **Rich Notifications** -- images, action buttons, badges, and custom sounds
- **In-App Messaging** -- banners, modals and full-screen messages designed on the dashboard and shown inside your app
- **Deep Linking** -- route users to specific screens in your app
- **Audience Segmentation** -- static and dynamic segments based on user behavior
- **Triggered Campaigns** -- send notifications based on in-app events
- **Goal Tracking** -- measure conversion events tied to notifications
- **Price Drop & Inventory Alerts** -- e-commerce trigger notifications
- **Subscriber Attributes** -- store custom key-value data per subscriber
- **Notification Analytics** -- track views, clicks, and conversions from the PushEngage dashboard
- **Swift & Objective-C** -- full support for both languages with example projects

---

## Installation

> **Swift Package Manager only from 1.2.0.** CocoaPods trunk became permanently read-only
> on December 2, 2026, so **1.1.0 is the last PushEngage version on CocoaPods**. Apps already
> on 1.1.0 or earlier keep installing and working as they are, but won't receive updates. To
> get 1.2.0 and later, [migrate to Swift Package Manager](#migrating-from-cocoapods-to-swift-package-manager).
>
> **Using Flutter or React Native?** The PushEngage plugin adds the iOS SDK for you. Follow the
> plugin's README instead of the steps below.

### Swift Package Manager

In Xcode, go to **File > Add Package Dependencies** and enter:

```
https://github.com/awesomemotive/pushengage-ios-sdk
```

Choose **Up to Next Major Version** from `1.3.0`, then link **PushEngage** to your app target and **PushEngageExtension** to your Notification Service / Content Extension target(s). In an Objective-C app, also link **PushEngageExtension** to the app target, so your code can read notification results.

In a `Package.swift`:

```swift
.package(url: "https://github.com/awesomemotive/pushengage-ios-sdk.git", from: "1.3.0")
```

and depend on `.product(name: "PushEngage", package: "pushengage-ios-sdk")` (app) or
`.product(name: "PushEngageExtension", package: "pushengage-ios-sdk")` (extensions).

### Migrating from CocoaPods to Swift Package Manager

Your code doesn't change; only how the SDK is added to your project.

1. Close Xcode. Remove the `pod 'PushEngage'` and `pod 'PushEngageExtension'` lines from your `Podfile`.
   - If they were your only pods, run `pod deintegrate`, then delete the `Podfile`, `Podfile.lock` and
     the CocoaPods-generated `.xcworkspace`.
   - Otherwise run `pod install` to remove them.
2. Open your project (`.xcodeproj`, or the `.xcworkspace` if you still use other pods) and add the
   package as described above, linking each product to the same targets the pods were in.
3. If a target fails to find `PushEngage` or `PushEngageExtension`, check that the product is listed
   under the target's **Build Phases > Link Binary With Libraries**.

> **Remove the pods completely.** Don't keep PushEngage in CocoaPods for one target while another
> target uses the Swift package (for example the app target on SPM and the extension on CocoaPods).
> Two copies of the same modules cause duplicate-symbol and module errors.

> **Upgrading from 0.1.x:** the SDK is now split into two modules, and your
> notification extension targets need three changes:
>
> 1. **Dependency** — link the `PushEngageExtension` product instead of `PushEngage`
>    in the extension target(s).
> 2. **Import** — `import PushEngage` → `import PushEngageExtension`
>    (Objective-C: `@import PushEngage;` → `@import PushEngageExtension;`).
> 3. **Call sites** — method names are unchanged, but the class is renamed:
>    replace the `PushEngage` prefix with `PushEngageExtension`, e.g.
>    `PushEngage.didReceiveNotificationExtensionRequest(...)` becomes
>    `PushEngageExtension.didReceiveNotificationExtensionRequest(...)`
>    (Objective-C: `[PushEngage ...]` → `[PushEngageExtension ...]`).
>
> App-target code is unchanged — keep the `PushEngage` product there, and all
> existing app APIs work as before.

> **Objective-C with modules disabled:** if an app target builds with
> `CLANG_ENABLE_MODULES = NO` (or uses Objective-C++), also
> `#import <PushEngageExtension/PushEngageExtension-Swift.h>` where you use the
> notification model types (`PENotification`, `PENotificationOpenResult`,
> `SubscriberDetailsData`) — without modules, the generated `PushEngage-Swift.h`
> only forward-declares types defined in the `PushEngageExtension` module.
> With modules enabled (the default), add `@import PushEngageExtension;` instead.

### Configure the App Group

The app and its notification extensions share SDK state (subscriber identity,
the logging flag, server-configured endpoints) through an App Group container.
Without it, extension processes start with a blank state on every delivery.

1. In Xcode, add the **App Groups** capability with the same group ID (e.g.
   `group.com.yourcompany.yourapp`) to your app target **and** every
   notification extension target.
2. Add the group ID to the `Info.plist` of the app target and of each
   extension target:

```xml
<key>PushEngage_App_Group_Key</key>
<string>group.com.yourcompany.yourapp</string>
```

---

## Quick Start

### 1. Initialize the SDK

**Swift:**

```swift
import PushEngage

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        // Initialize PushEngage
        PushEngage.setAppID(id: "YOUR_APP_ID")
        PushEngage.setInitialInfo(for: application, with: launchOptions)

        return true
    }
}
```

**Objective-C:**

```objc
#import <PushEngage/PushEngage-Swift.h>

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    [PushEngage setAppIDWithId:@"YOUR_APP_ID"];
    [PushEngage setInitialInfoFor:application with:launchOptions];

    return YES;
}
```

### 2. Request Permission & Subscribe

**Swift:**

```swift
PushEngage.requestNotificationPermission { granted, error in
    if granted {
        print("User subscribed to push notifications")
    }
}
```

**Objective-C:**

```objc
[PushEngage requestNotificationPermissionWithCompletion:^(BOOL granted, NSError * _Nullable error) {
    if (granted) {
        NSLog(@"User subscribed to push notifications");
    }
}];
```

### 3. Handle Notification Opens

**Swift:**

```swift
PushEngage.setNotificationOpenHandler { result in
    let action = result.notificationAction
    // Skip links the SDK already opened (PushEngageAutoHandleDeeplinkURL = YES in Info.plist).
    guard let url = action.url, !action.urlOpenedBySdk else { return }
    print("Notification opened with link: \(url)")
}
```

**Objective-C:**

```objc
@import PushEngage;
@import PushEngageExtension; // PENotificationOpenResult and PENotificationAction

[PushEngage setNotificationOpenHandlerWithBlock:^(PENotificationOpenResult * _Nullable result) {
    __auto_type action = result.notificationAction;
    // Skip links the SDK already opened (PushEngageAutoHandleDeeplinkURL = YES in Info.plist).
    if (action.url == nil || action.urlOpenedBySdk) { return; }
    NSLog(@"Notification opened with link: %@", action.url);
}];
```

`notificationAction` tells you what was tapped:

| Property | What it holds |
|----------|---------------|
| `url` | The link of what was tapped: the notification's deep link (or its launch URL if it has none) for a body tap, or the button's ID for a button whose ID is a link (`scheme://…`). `nil` when there is no link. |
| `urlOpenedBySdk` | `true` when the SDK already opened `url` itself, so your app shouldn't open it again. |
| `actionType` | `.opened` for a tap on the notification itself, `.taken` for a button tap. Before SDK 1.3.0 it was `.taken` for every tap. |
| `actionID` | For a button tap, the button's ID. For a body tap, the link. `nil` when the SDK opened the link. Kept for existing apps; `url` and `urlOpenedBySdk` are clearer for new code. |

#### Who Opens the Link

By default the SDK doesn't open a notification's link: it hands it to your handler as `actionID`,
and your app navigates. Two Boolean keys in your app's `Info.plist` change that. Both default to NO
when they're missing. Sponsored notifications are the exception: the SDK always opens their link
and doesn't call your handler.

The Android SDK defaults the other way: it opens the link itself unless you turn
`com.pushengage.auto_handle_deeplink_url` off. If your app runs on both, set the switch on each so
they behave the same, and check `urlOpenedBySdk` in your handler on both.

| Key | What it does |
|-----|--------------|
| `PushEngageAutoHandleDeeplinkURL` | YES: the SDK opens `http`/`https` links itself, and your handler gets `urlOpenedBySdk = true` (and `actionID = nil`). Other links, such as custom URL schemes, still go to your handler. |
| `PushEngageInAppEnabled` | Only applies when the SDK opens the link. YES: the link opens in a web view inside your app. NO: it opens in Safari. It doesn't affect in-app messages. |

```xml
<key>PushEngageAutoHandleDeeplinkURL</key>
<true/>
<key>PushEngageInAppEnabled</key>
<true/>
```

---

## In-App Messaging

In-app messages are configured on the PushEngage dashboard and render as HTML overlays inside your
app. They need no extra setup beyond [Quick Start](#quick-start) step 1: `setInitialInfo` starts
In-App Messaging and syncs campaigns on app open. No push subscription or notification permission
is required. Link `PushEngage` in your app target only; In-App Messaging does not run in
the Notification Service/Content extensions.

### Triggering In-App Messages

Fire an event to display campaigns configured with a matching custom trigger. Parameters are
optional and are compared as strings (`2` matches `"2"`).

**Swift:**

```swift
PushEngage.triggerIAMEvent(eventName: "onboarding_complete",
                           parameters: ["step": "finished"]) { success, error in
    if let error = error {
        print("Failed to trigger in-app message: \(error.localizedDescription)")
    }
}
```

**Objective-C:**

```objc
[PushEngage triggerIAMEventWithEventName:@"onboarding_complete"
                              parameters:@{@"step": @"finished"}
                       completionHandler:^(BOOL success, NSError * _Nullable error) {
    if (error) {
        NSLog(@"Failed to trigger in-app message: %@", error.localizedDescription);
    }
}];
```

The completion reports an error only for an empty event name. A successful completion means the
event was processed, not that a message was shown: nothing displays if no synced campaign matches.

### Handling Custom Actions

Buttons with the `open_url`, `dismiss` and `request_notification_permission` actions are handled
by the SDK. Buttons with a **Custom action** call your handler. Route on `parameters["action"]`,
the Action name entered for the button on the dashboard. `actionId` is the button's internal key
(e.g. `"t04B05"`), generated by the dashboard; don't route on it.

**Swift:**

```swift
PushEngage.setIAMCustomActionHandler { actionId, parameters in
    switch parameters["action"] {
    case "open_offers":
        // navigate to your offers screen
        break
    default:
        break
    }
}
```

**Objective-C:**

```objc
[PushEngage setIAMCustomActionHandler:^(NSString * _Nonnull actionId,
                                        NSDictionary<NSString *, NSString *> * _Nonnull parameters) {
    if ([parameters[@"action"] isEqualToString:@"open_offers"]) {
        // navigate to your offers screen
    }
}];
```

The handler cannot be unregistered; set it once, e.g. in `didFinishLaunching`.

### Open URL Actions

Buttons with an **Open URL** action open `http`/`https` links in the system browser; a URL without a
scheme is treated as `https`. Other schemes, including custom app deep links such as `myapp://…`, are
not opened. To navigate inside your app, use a **Custom action** and route on `parameters["action"]`
in your handler.

### Keeping Banners Clear of Your Navigation

Top and bottom banners sit just inside the screen's safe area, so a bottom banner can cover your
app's tab bar or toolbar. Set an insets provider to tell the SDK how much extra space to keep, in
points. Set it once at launch, for example in `application(_:didFinishLaunchingWithOptions:)`.
Center and full-screen messages are not affected, and without a provider the layout is unchanged.

The SDK calls the provider on the main thread right before each top or bottom banner appears, and
again when the screen size or device orientation changes while it shows, so it can measure what is on
screen. It isn't called at other times, so a tab bar that hides or appears mid-display doesn't move
the banner until then. The
SDK keeps the provider until you replace it, so capture view controllers weakly (`[weak self]`). If
the space never changes, just return it:

```swift
PushEngage.setIAMInsetsProvider { _ in
    UIEdgeInsets(top: 0, left: 0, bottom: 64, right: 0)
}
```

To follow a tab bar across screens, devices and orientations, measure it. This keeps banners clear
of a `UITabBarController`'s tab bar (including one inside a navigation controller, a presented
screen or a SwiftUI `TabView`): bottom banners sit above a tab bar at the bottom, and on iPad with
iOS 18 or later, where the tab bar is at the top, top banners sit below it. Banners drop back to the
normal position on screens that hide the tab bar:

```swift
PushEngage.setIAMInsetsProvider { _ in
    guard let window = UIApplication.shared.connectedScenes
              .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
          let tabs = visibleTabBarController(from: window.rootViewController) else { return .zero }
    if tabs.tabBar.window != nil {
        // Tab bar at the bottom: keep bottom banners above it. The SDK already
        // keeps clear of the safe area itself.
        guard !tabs.tabBar.isHidden else { return .zero }
        let bar = tabs.tabBar.convert(tabs.tabBar.bounds, to: window)
        let bottom = window.bounds.height - window.safeAreaInsets.bottom - bar.minY
        return UIEdgeInsets(top: 0, left: 0, bottom: max(0, bottom), right: 0)
    }
    // iPad on iOS 18 and later shows the tab bar at the top, in a view of its own.
    // The screen's safe area already makes room for it, so keep top banners below that.
    guard #available(iOS 18.0, *), tabs.traitCollection.userInterfaceIdiom == .pad,
          !tabs.isTabBarHidden else { return .zero }
    var screen = tabs.selectedViewController
    while let nav = screen as? UINavigationController { screen = nav.topViewController }
    guard let screen else { return .zero }
    let top = screen.view.safeAreaInsets.top - window.safeAreaInsets.top
    return UIEdgeInsets(top: max(0, top), left: 0, bottom: 0, right: 0)
}

/// Finds the tab bar controller on screen, even when it isn't the window's root.
@MainActor
func visibleTabBarController(from controller: UIViewController?) -> UITabBarController? {
    guard let controller else { return nil }
    if let tabs = controller as? UITabBarController { return tabs }
    if let presented = controller.presentedViewController,
       let tabs = visibleTabBarController(from: presented) { return tabs }
    for child in controller.children {
        if let tabs = visibleTabBarController(from: child) { return tabs }
    }
    return nil
}
```

For a custom tab bar, return its height instead.

Only `top` is used for top banners and only `bottom` for bottom banners. `message.messageId` and
`message.position` tell you which banner is being laid out, for example to let one campaign sit
flush at the bottom. Pass `nil` to remove the provider. Negative values count as 0, and the SDK caps
the space at half the screen's usable height so a banner always stays visible.

```objc
[PushEngage setIAMInsetsProvider:^UIEdgeInsets(PEIAMMessageInfo * _Nonnull message) {
    return UIEdgeInsetsMake(0, 0, 64, 0);
}];
```

### Background Refresh (optional)

Campaigns always refresh on app open. To also let iOS refresh them while the app is in the
background, opt in by adding the task identifier to your app's `Info.plist`:

```xml
<key>BGTaskSchedulerPermittedIdentifiers</key>
<array>
    <string>com.pushengage.iam.refresh</string>
</array>
```

and enabling **Background Modes → Background fetch** in your target's Signing & Capabilities. iOS
decides when these refreshes run. Without this opt-in the SDK logs one message at launch and keeps
refreshing on app open.

---

## API Overview

| Category | Methods |
|----------|---------|
| **Setup** | `setAppID`, `setInitialInfo`, `setEnvironment`, `enableLogging`, `swizzleInjection`, `setBadgeCount`, `getSdkVersion` |
| **Permissions** | `requestNotificationPermission`, `getNotificationPermissionStatus` |
| **Subscription** | `subscribe`, `unsubscribe`, `getSubscriptionStatus`, `getSubscriptionNotificationStatus` |
| **User Identity** | `identify`, `logout`, `addProfile` |
| **Subscriber Data** | `getSubscriberId`, `getSubscriberDetails` |
| **Attributes** | `addSubscriberAttributes`, `setSubscriberAttributes`, `getSubscriberAttributes`, `deleteSubscriberAttributes` |
| **Segments** | `addSegments`, `removeSegments`, `addDynamicSegments` |
| **Events** | `sendTriggerEvent`, `sendGoal`, `trackEvent`, `addAlert` |
| **Campaigns** | `automatedNotification` (enable/disable) |
| **Notification Handlers** | `setNotificationOpenHandler`, `setNotificationWillShowInForegroundHandler` |
| **In-App Messaging** | `triggerIAMEvent`, `setIAMCustomActionHandler`, `setIAMInsetsProvider` |
| **AppDelegate Forwarding** | `registerDeviceToServer`, `receivedRemoteNotification`, `didReceiveRemoteNotification`, `willPresentNotification` (required when swizzling is disabled) |

**Notification Service / Content Extension API** (call on `PushEngageExtension`, from your extension target):

| Method | Where to call it |
|--------|------------------|
| `didReceiveNotificationExtensionRequest(_:bestContentHandler:)` | `UNNotificationServiceExtension.didReceive(_:withContentHandler:)` |
| `serviceExtensionTimeWillExpire(_:content:)` | `UNNotificationServiceExtension.serviceExtensionTimeWillExpire()` |
| `getCustomUIPayLoad(for:)` | `UNNotificationContentExtension.didReceive(_:)` |

SDK logging inside extension processes follows the app's
`PushEngage.enableLogging` setting automatically (persisted via the shared app
group) — no extra call is needed in extension code.

> **Threading:** completion handlers are not guaranteed to be invoked on the
> main queue — network-backed calls (subscriber data, attributes, goals,
> events) complete on a background queue. Dispatch to the main queue before
> updating UI from a completion handler.

Full API reference: [iOS SDK Public APIs](https://pushengage.com/api/mobile-sdk/iOS-sdk)

---

## Example Projects

This repo includes two complete example apps:

- **`PushEngageExample/`** -- Swift example with notification service and content extensions
- **`PushEngageExampleObjectiveC/`** -- Objective-C example demonstrating the same features

---

## Documentation

- [Installation Guide](https://www.pushengage.com/documentation/how-to-set-up-ios-app-push-notifications-with-pushengage/) -- step-by-step setup
- [APNS Certificate Guide](https://www.pushengage.com/documentation/guide-to-creating-ios-apns-certificate/) -- creating your Apple Push Notification certificate
- [iOS SDK API Reference](https://pushengage.com/api/mobile-sdk/iOS-sdk) -- complete API docs
- [PushEngage Dashboard](https://app.pushengage.com) -- manage campaigns and analytics

---

## Requirements

| Requirement | Minimum |
|-------------|---------|
| iOS | 15.0+ |
| Xcode | 15+ |
| Swift | 5.9+ |
| Objective-C | Supported |

---

## Support

Having trouble? We're here to help.

- **Issues & Bugs** -- [Open a GitHub issue](https://github.com/awesomemotive/pushengage-ios-sdk/issues)
- **General Support** -- Contact us from your [PushEngage dashboard](https://app.pushengage.com) or email [care@pushengage.com](mailto:care@pushengage.com)

---

## License

MIT -- see [LICENSE](LICENSE) for details.
