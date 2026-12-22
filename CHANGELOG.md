# Changelog

All notable changes to the PushEngage iOS SDK are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.3.0] - 2026-12-22

### Security
- **In-app message content is locked down.** Campaign HTML can no longer run its own
  JavaScript or send data anywhere: no network requests, form submissions, remote scripts or
  non-YouTube frames. Buttons built in the dashboard editor (`PEBridge.handleAction('…')` or
  `data-pe-action-id`) keep working, because the SDK now wires them itself.
- **Links leave the app only when the user taps them.** Automatic redirects and form
  submissions inside a message are blocked instead of opening Safari.
- **In-app messages use their own private website storage**, kept in memory and separate
  from your app's web views and cookies.
- **The SDK's in-app requests no longer carry your app's cookies.**
- **Server-provided addresses are used only when they are plain `https` addresses** with no
  query or fragment, for in-app, push and analytics requests. Otherwise the SDK uses its
  default.

### Changed
- Campaign JavaScript, `http` images and media, forms and non-YouTube frames no longer work
  inside in-app messages. Messages built with the dashboard editor are unaffected.
- **YouTube videos play inside the message.** Previously they opened in Safari as soon as the
  message appeared. Message pages now load under the address `https://<your bundle ID>`, which
  YouTube requires, so image and video hosts see your bundle ID as the referrer. Relative
  image, style and script links in a message are blocked rather than requested from that
  address.
- A malformed campaign is now skipped instead of stopping every campaign from syncing, and a
  campaign larger than 1 MB is skipped.
- A message whose content reports an invalid height, or no height within a moment, is shown at
  its default height instead of staying hidden.
- A message's display duration now starts when the message appears, not when it starts
  loading.
- **Changing the App ID now switches sites cleanly.** The previous site is told the device
  unsubscribed, its subscriber and in-app data are cleared on the device, and the device
  registers with the new App ID. Before, the device kept the previous site's subscriber and
  in-app messages and never registered on the new site.

### Fixed
- Crashes caused by deeply nested JSON in server responses, campaign rules or push payloads.
- A crash when an in-app message reported an invalid content height.
- A crash when a saved server address was invalid; the SDK now falls back to its default.
- A crash when subscriber attributes, identify fields, alerts or dynamic segments contained
  NaN or infinite numbers. The call now fails and the app keeps running.
- Notifications whose image could not be downloaded (for example a non-`https` link) now
  appear right away instead of waiting for the extension's time limit.
- A notification image that finished downloading after the extension's time limit could
  still be attached.
- A crash when the badge count overflowed.
- The main thread no longer blocks while the SDK syncs after a notification permission change.
- When notification permission changed several times in quick succession, the server could
  end up with an older status. The latest status now always wins.
- A background SDK task cancelled at the moment it started could never finish.
- Slow processing of malformed campaign HTML, which could freeze the screen.
- On sites that delete subscribers when notifications are disabled, turning notifications back
  on in Settings left the device unsubscribed on the server while the app reported it could
  receive pushes.
- Turning notifications back on in Settings re-subscribed a user who had called
  `unsubscribe()`.
- `sendGoal` never called its completion handler when the request failed.
- A push link with an uppercase scheme, such as `HTTPS://`, opened nothing when tapped.
- A push image whose URL has no usable file extension (for example `image.png&text=…`) was
  dropped even though it downloaded.
- An in-app message that had been scrolled could be sized too small after a rotation, leaving
  its buttons out of reach.
- A tap on the notification itself was reported to the open handler as a button tap
  (`actionType` `.taken`). It is now `.opened`, as on Android; button taps stay `.taken`.
  `actionID` and the `actionSelected` key in `additionalData` are unchanged.
- With `PushEngageAutoHandleDeeplinkURL` on, a tap on a button whose ID is an `http` or
  `https` link was counted on the dashboard as a click on the notification, not on the button.
- A tap on the notification itself was counted as a button click when its link was the same as
  a button's ID.

## [1.2.0] - 2026-12-06

### Added
- **Keep banners clear of your app's navigation.** Top and bottom banner in-app
  messages can now keep extra space from the screen edge, so a bottom banner no longer
  has to cover your tab bar. Set `setIAMInsetsProvider(_:)`: the SDK asks it
  for the space right before each banner appears and when the screen size or
  orientation changes, so your app can
  return a fixed value or measure its current layout. Center and full-screen messages
  are unchanged, and without a provider banners are laid out exactly as before. See
  the README's "Keeping Banners Clear of Your Navigation".
- **`url` and `urlOpenedBySdk` on notification taps.** `PENotificationAction` now has
  `url`, the link of what was tapped (deep link, launch URL or a button's link), and
  `urlOpenedBySdk`, which is `true` when the SDK already opened that link. The Android
  SDK has the same two fields. `actionID` is unchanged, so existing apps keep working.

### Changed
- **Swift Package Manager only.** CocoaPods trunk became permanently read-only on
  December 2, 2026, so 1.1.0 is the last version published to CocoaPods. Versions
  already installed with CocoaPods keep working as they are, but won't receive
  updates. From 1.2.0, add the SDK with Swift Package Manager from
  `https://github.com/awesomemotive/pushengage-ios-sdk`; the README has steps to
  migrate from CocoaPods. Existing APIs are unchanged.

### Fixed
- **Crash on launch with in-app messaging in apps that use Apple Pay.** Apps that link
  PassKit (and GameKit, FinanceKitUI or ProximityReader) crashed with
  `"IAMMessage" is not a subclass of NSManagedObject` as soon as an in-app campaign
  synced. The SDK's internal storage classes now have names that can't clash with
  Apple's frameworks. Existing stored campaigns and display history are kept; no
  changes are needed in your app.
- **`logout(fieldNames: ["profile_id"])` not clearing the profile ID.** After setting
  the profile ID with `addProfile(for:)`, logging it out could be skipped without
  reaching the server if `identify` or `logout` had run in the previous 24 hours. The
  profile ID is now cleared as expected.
- **Notifications with a number or boolean in their additional data.** A notification
  whose additional data had a value that wasn't text, such as `{"count": 5}`, lost its
  image and action buttons, reached your notification open handler with no data, and
  wasn't counted in delivery and click analytics. Such values now reach your app as
  text (`"5"`, `"true"`), and the rest of the notification is read as normal.
- **Notifications with an empty deep link.** A tap on a notification whose deep link was
  empty didn't use its launch URL: the SDK didn't open it, and your handler got an empty
  `actionID`. The launch URL is now used, as if there were no deep link.

## [1.1.0] - 2026-09-30

### Added
- **In-App Messaging.** Design messages on the PushEngage dashboard and show them inside
  your app — no push subscription or notification permission required.
  - Four layouts: top banner, bottom banner, center modal and full screen, rendered as
    designed in the dashboard editor and sized for iPhone, iPad and landscape.
  - Show a message when the app opens (optionally after a delay) or when your app reports
    an event with `triggerIAMEvent(...)`, including conditions on the event's parameters.
  - Target messages with audience rules, segments and subscriber attributes, schedule start
    and end dates, and control how often each user sees them (one time, recurring or
    capped) and which shows first when several are eligible.
  - Button actions to open a URL, dismiss, or run a custom action in your app via
    `setIAMCustomActionHandler(_:)`, which receives the dashboard's action name in
    `parameters["action"]`.
  - A "request notification permission" button that shows the system prompt and
    subscribes the user as soon as they allow it — no extra code in your app.
  - Impressions, clicks and closes reported to the dashboard, queued while offline and
    sent automatically when connectivity returns.
- **Background campaign refresh (opt-in).** Campaigns stay fresh even while the app is in
  the background, using `BGTaskScheduler`. To enable it, add
  `com.pushengage.iam.refresh` to `BGTaskSchedulerPermittedIdentifiers` in your
  `Info.plist` and turn on **Background Modes → Background fetch**; without it, campaigns
  refresh on app open as before.

### Changed
- The minimum supported iOS version is now **15.0**, the lowest version Xcode 27 builds for.

## [1.0.0] - 2026-07-07

### Changed
- **The SDK now ships as two modules**, so notification extensions only link what they
  need:
  - `PushEngage` — link to your app target (unchanged).
  - `PushEngageExtension` — link to your Notification Service and Notification Content
    extension targets, and call `PushEngageExtension.didReceiveNotificationExtensionRequest(...)`
    there. See the README's "Upgrading from 0.1.x" section for the full migration steps.

### Improved
- Reliable push delivery for CocoaPods integrations, including development builds.
- Click and view tracking completes even when the app is suspended.
- `PushEngage.enableLogging` now also applies inside notification extensions.
- Errors are always written to the unified logging system (privacy-redacted on
  end-user devices), so integration problems are easy to diagnose.

## [0.1.0] - 2026-06-08

### Added
- **User identification.** `identify(fields:completionHandler:)` links a subscriber to your
  own user fields (name, email, phone, profile ID and more), and
  `logout(fieldNames:completionHandler:)` clears them while keeping the device subscribed.
- **Custom event tracking.** `trackEvent(name:properties:...)` sends in-app actions such as
  add-to-cart or purchase, so they can start or stop workflow campaigns.
- `getSdkVersion()` returns the SDK version, handy for support and about screens.

## [0.0.6] - 2025-08-21

### Added
- Notification permission APIs: `requestNotificationPermission(completion:)` now reports
  the result, and `getNotificationPermissionStatus()` returns the current status.
- Subscription control: `subscribe`, `unsubscribe`, `getSubscriptionStatus`,
  `getSubscriptionNotificationStatus` and `getSubscriberId`, each with a completion
  handler.

### Improved
- `setEnvironment(environment:)` now takes a typed `PEEnvironment`.

## [0.0.5] - 2024-11-19

### Added
- Custom URL schemes for deep links.

### Improved
- More reliable deep link handling.

## [0.0.4] - 2024-08-19

### Added
- Swift Package Manager support.

## [0.0.3] - 2024-06-05

### Added
- Trigger campaigns.
- Goal tracking.

## [0.0.2] - 2023-11-24

### Improved
- General performance improvements.

## [0.0.1] - 2021-10-07

### Added
- Initial release: push notifications for iOS apps.

[1.3.0]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/1.3.0
[1.2.0]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/1.2.0
[1.1.0]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/1.1.0
[1.0.0]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/1.0.0
[0.1.0]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.1.0
[0.0.6]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.6
[0.0.5]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.5
[0.0.4]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.4
[0.0.3]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.3
[0.0.2]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.2
[0.0.1]: https://github.com/awesomemotive/pushengage-ios-sdk/releases/tag/0.0.1
