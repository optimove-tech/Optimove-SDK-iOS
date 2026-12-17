# Changelog


## 6.15.2

- Fix the tenant configuration being downloaded in full on every launch. It exceeded the size `URLSession` will store in `URLCache.shared`, so it was never cached and never revalidated. Configuration networking now uses its own cache with a larger capacity, and the response is served from disk while fresh or revalidated with `If-None-Match`.
- Fix `stopDispatchTimer()` starting the dispatch timer instead of stopping it when called off the main thread.
- Fix a crash when parsing a notification payload that carries `k.message` without a well-formed `data.id`. The payload is now treated as not belonging to the SDK and forwarded to the host app's delegate, as any other unrecognised notification is.
- Fix blurry push notification images on Retina screens. The notification service extension requested images from the media resizer at the screen width in points, but the resizer treats the width as pixels, so a 393 pt wide @3x screen got a 393 px wide image that was upscaled about three times. The width is now the screen width multiplied by the screen scale (1179 px in that example). Full `http(s)://` image URLs are not resized and are unaffected.
- The notification service extension now stops downloading a push image after 20 seconds. Before, a slow download could outlast the time iOS gives the extension, and iOS then showed the notification without its action buttons and badge. Now the notification is shown with them, without the image.
- Fix an `EXC_BAD_ACCESS` crash in session tracking. The session idle timeout fired on a background queue and cleared its own reference there while the main thread could replace or clear the same reference, which could release it twice. The timeout now runs on the main queue, where the app lifecycle notifications arrive, and is cancelled when the app becomes active or becomes inactive again.

## 6.15.1

- Fix the CocoaPods build of `OptimoveSDK` failing on `UNAuthorizationStatus.provisional` (iOS 11 deployment target). `OptimoveSDK` 6.15.0 was not published to CocoaPods; use 6.15.1.

## 6.15.0

- Push: the SDK now always registers a push token, whatever the notification permission (like the Android SDK), so silent pushes can reach users who haven't allowed notifications. `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` therefore now fires for users who denied, or haven't yet granted, permission; apps that assume a token means permission should check it themselves. `pushUnregister()` is still a full opt-out.
- Add `OptimoveOverlayMessaging.setClosedListener(_:)` — register an `OverlayClosedListener` closure that is called when an overlay leaves the screen. It fires once for every presented message with an `OverlayCloseReason`: `.actioned` (the user interacted with the message, e.g. tapped an action button), `.dismissed` (closed without interacting: close button, backdrop tap) or `.error` (presentation failed). `hide()` is not a close, and messages the interceptor defers or discards never fire. This is an observer only, separate from `setActionHandler`; it cannot block or override a close.
- Fix an overlay that failed to resolve the IAR URL staying in the queue forever and blocking later overlays. It is now treated as a presentation error.
- Fix a repeated close or error report for the same overlay (e.g. a web view load failure followed by a content process termination) dropping the next queued overlay before it was shown.

## 6.14.0

- Add Live Activities (iOS 18+). Call `enableLiveActivities(YourAttributes.self)` on the config builder after conforming the host `ActivityAttributes` type to `OptimoveLiveActivityAttributes` in the app target (not the widget). The SDK reports `k.liveActivity.pushToStartTokenRegistered` and `k.liveActivity.started` (the latter only when `optimoveActivityId` is set). ActivityKit is weakly linked.

## 6.13.0

- Gamify: the optional `gamify` block of the tenant configuration (`adactUrl`, `loyaltyWidgetUrl`) is now parsed and applied, so neither URL is hardcoded by the host app.
- Gamify: federated auth for the loyalty widget. New `GamifyWidgetSDK.openWidget(from:params:)` opens `{loyaltyWidgetUrl}/{tenantId}[/brand/{brand}]/{userId}`, defaulting to the identified SDK user. When `enableAuth()` is used, a JWT for that user is fetched from the `AuthTokenProvider` and passed in the widget's INIT message; if the token can't be fetched the widget closes instead of opening unauthenticated.
- Deprecated `GamifyWidgetSDK.initialize(widgetUrl:adactUrl:)` and `open(from:userId:token:)`. Both URLs come from the tenant configuration and the token from the `AuthTokenProvider`; use `openWidget(from:params:)` for the loyalty widget, and `openAdactCampaign(from:params:)` needs no setup. Until removed, `open` opens the URL passed to `initialize` as given (or the tenant-configured widget if `initialize` was not called) and ignores its `token` argument; federated auth applies. An `adactUrl` passed to `initialize` is used only when the tenant configuration has none.

## 6.12.1

- Fix in-app and overlay messages ignoring the host app's supported orientations. The message window now uses the orientations of the host's top view controller at the time the message is shown, so an orientation-restricted app (e.g. landscape-only) no longer rotates while a message is displayed.

## 6.12.0

- Add `OptimoveOverlayMessaging.hide()` / `show()` — temporarily take a displayed overlay off screen and restore it in place, for hosts that need the screen for a higher-priority popup of their own. The message resumes where it was, with no re-trigger and no second interceptor call. Messages arriving while hidden are held until `show()`.

## 6.11.0

- Add federated JWT authentication support. Use `enableAuth()` on the config builder to supply a token provider. The SDK attaches `X-User-JWT` to all user-identified requests (OptiTrack, RealTime, PreferenceCenter, EmbeddedMessaging, AnalyticsHelper, InAppManager).
- Add `X-Optimove-Auth-Capable: 1` header to all requests to signal auth-capable SDK versions to backends.
- Fix multi-customer event batching: OptiTrack/RealTime now group events by customer identity so each request carries a single valid JWT. AnalyticsHelper fetches events per user to ensure JWT matches the batch.

## 6.10.0

- Add Adact campaign support to `GamifyWidgetSDK`: `initialize(widgetUrl:adactUrl:)`, `openAdactCampaign(from:params:)`, `closeAdactCampaign()`, `closeWidget()`, and `buildAdactCampaignUrl(params:)`. Opens `{adactUrl}/embedded/{campaignId}` with optional `cid` and `customerIdToken` query params (same contract as the Web / Android SDKs). Adact does not use the loyalty READY→INIT handshake.

## 6.9.0

- Add `OptimoveConfigBuilder.enableOverlayMessaging(sessionLengthMinutes:)` overload to configure the overlay messaging session window in minutes (minimum 15). The existing `enableOverlayMessaging(sessionLengthHours:)` overload is unchanged.

## 6.8.0

- Add `OptimoveOverlayMessaging.setActionHandler(_:)` — register a handler to intercept overlay CTA clicks and perform custom navigation instead of the SDK opening the URL.

## 6.7.0

- Add Gamify Widget SDK — `GamifyWidgetSDK.initialize(widgetUrl:)` and `GamifyWidgetSDK.open(from:userId:token:)` present the widget in a modal `WKWebView` with a JS bridge for `READY` / `INIT` / `CLOSE` handshakes.

## 6.6.0

- Implementation for Overlay Messaging channel. Check optimove developer docs for more.

## 6.5.0

- Add `postpone()` to the In-App Message Interceptor API. When called, the message is not displayed and not marked as dismissed — it is moved to the back of the queue and will be re-intercepted on the next natural presentation trigger (e.g. app foreground, push tickle). Existing `show()` and `suppress()` behavior is unchanged.
- Fix dismissed non-inbox in-app messages reappearing after app reopen due to race between local DB cleanup and backend sync. Dismissed rows are now kept for 1 hour before eviction.

## 6.4.1

- Correct parsing of Embedded Messaging V2 endpoint response

## 6.4.0

- Update delayed configuration to no longer require a redundant region parameter. Region is now inferred from credentials. Deprecated `OptimoveConfigBuilder.init(region:features:)` — use `init(features:)` instead.

## 6.3.0

- Add In-App Message Interceptor API `OptimoveInApp.setInAppMessageInterceptor(_:)` to allow apps to control when in-app messages are shown or suppressed based on custom logic. If no decision is made within the timeout (default 5s), the message is automatically suppressed.

## 6.2.6

- Remove semaphore wait in session end to avoid QoS inversion during background flush

## 6.2.5

- Update storage directory helpers: `optimoveURL()` uses Application Support with Caches/temp fallback and `temporaryURL()` returns system temp; no directory creation.

## 6.2.4

- Updated Embedded Messages to use the V2 endpoints

## 6.2.3

- Fix potential crash when handling push notifications due to method swizzling target resolution in apps using delegate forwarding patterns (such as Flutter)

## 6.2.2

- Add the Embedded messaging APIs for GetMessages, Mark as Read, Send metrics

## 6.2.1

- Resolve issue where images with query parameters in dynamic image URLs were not displaying correctly

## 6.2.0

- Add support for coexisting with other push notification SDKs by resolving race conditions when multiple SDKs swizzle the following UIApplicationDelegate methods:
  - `UIApplicationDelegate.application(:didRegisterForRemoteNotificationsWithDeviceToken:)`
  - `UIApplicationDelegate.application(:didFailToRegisterForRemoteNotificationsWithError:)`
  - `UIApplicationDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`
- Fix swizzling forwarding for apps that use UIApplicationDelegateAdaptor

## 6.1.0

- Fix invalidating sessions on NetworkClientImpl deinit
- Fix removed tasks to support pre 5.5 swift versions
- Fix Xcode 16 OpitmoveSDK warnings

## 6.0.2

- Fix same immediate events sent multiple times

## 6.0.1

- Fix in app presentation issue in orientation change

## 6.0.0

- Add Preference Center feature. The new functionality is available through the following methods:
  - `OptimovePreferenceCenter.getInstance().setCustomerPreferencesAsync()`
  - `OptimovePreferenceCenter.getInstance().getPreferencesAsync()`

Breaking changes:

- iOS 13 required for using Preference Center
- removed `OptimoveConfigBuilder.setCredentials` unintentionally public method

## 5.9.0

- Remove `SetUserAgent` event

## 5.8.0

- Add a new public API `Optimove.shared.urlOpened(url: url)` to allow easily forwarding urls to Optimove instead of relying on AppDeletegate's `application(_:continue:restorationHandler:)`
- Fix deeplink decoding issue
- Fix immediate initialization of the SDK

## 5.7.0

- Add Privacy Manifest
- Fix explicit `self` for `weak self` captures to allow pre 5.8 Swift compilation
- Remove web to app banner code

## 5.6.0

- Support the delayed configuration for SDK. Add new public APIs:
  - `OptimoveConfigBuilder(region: Region, features: [Feature])` - call for creating delayed configuration builder.
  - `Optimove.setCredentials(optimoveCredentials: String?, optimobileCredentials: String?)` - call for setting credentials for delayed configuration.

## 5.5.0

- Add a new public API `Optimove.shared.trackOpenMetric(userInfo: [AnyHashable: Any])` - to track the open metric of a push notification, when UserNotificationCenter delegate is not available.
- Increased the minimum supported iOS version to 12.0 for Carthage builds.

## 5.4.0

- Add the initial visitor identifier getter to public API. The new API is public available via the following methods:
  - `Optimove.getInitialVisitorID()`.
  - `Optimove.shared.getInitialVisitorID()`.

## 5.3.0

- Add ability to pause & resume in-app message display (#72)
- Improve Kumulos to Optimove SDK upgrade path (#71)

## 5.2.2

- Fixed a crash when there are too many event parameters reported.

## 5.2.1

- Avoid force-unwrapping of NSManagedObjectContext, which could be the reason for occasional crashes.

## 5.2.0

- In order to support geofencing and beacons, add public API methods to track location and beacon proximity.

## 5.1.1

- Expose methods to support hybrid SDKs

## 5.1.0

- **added** `signOutUser` API - Unassociate the current customer with the device, returning to a anonymous visitor state

- **added** `pushUnregister` API - Opt the device out from push notifications

## 5.0.0

Major breaking update - [Migration guide](https://github.com/optimove-tech/Optimove-SDK-iOS/wiki/Migration-guide-from-3.x-to-5.x)

- Deprecated OptiPush and implemented new messaging platform
- Added In-App Messaging, Message Inbox and Deferred Deep Linking features

## 3.6.0 (unreleased)

- **added** `getVisitorID` API.

## 3.5.4

- **fix** calling `registerUser` API with previously reported email resulted in user id report failure.

## 3.5.3

- **fix** using `registerUser` call.

## 3.5.2

- **remove** AdSupport dependencies.

## 3.5.1

- **fix** using the pipeline before configs are ready.

## 3.5.0

- **added** push notifications channels.

## 3.4.2

- added a safe way of preforming CoreData Context's operations.

## 3.4.1

- **fix** AppGroup migration.

## 3.4.0

- **added** generating and handling of a request tracing ID.

## 3.3.0

- **change** migrate the storage from an App Group to an main container.
- **support** iOS 14.
- **fix** a generation of an update visitor id.

## 3.2.0

- **add** new deeplinks - no need to convert from dynamic links.
- **fix** do not send events with errors to realtime.
- **fix** crash in NSE.

## 3.1.1

- **fix** Attempted to dereference garbage pointer: #16.

## 3.1.0

- **add** events flow visibility (validation results as a part of an event).
- **add** `eventId` in the event metadata.
- **add** CoreData migration.
- **improve** Notification Service extension - reduce memory consumption.
- **improve** APNS-token gathering.

## 3.0.1

- **fixed** core data a context concurrency violation.

## 3.0.0

Major breaking update - [Migration guide](https://github.com/optimove-tech/Optimove-SDK-iOS/wiki/Migration-guide-from-2.x-to-3.x)

- **add** a support of the new Optistream events.
- **add** Airship integration.
- **improve** persistent layer for events.
- **change** global config to v4.
- **remove** the Matomo SDK dependency.
- **remove** deprecated API.

## 2.12.1

- **fix** calling UIKit method in the Main thread.

## 2.12.0

- **added** fetching geo-location data if available.
- **change** default endpoint for remote logging.

## 2.11.1

- **fix** saving a control state of a push campaign.

## 2.11.0

- **add** method `disablePushCampaigns`.
- **add** method `enablePushCampaigns`.

## 2.10.0

- **add** SPM support.
- **remove** test mode API.
- **remove** firebase dependency.

## 2.9.1

- **hotfix** safety wrap the SDK initialization to prevent from a crash regarding a corrupt file system access.

## 2.9.0

- **fix** carthage firebase dependency for version 6.15.
- **fix** set_user_id issue if it calls before `configure`.

## 2.8.1

- **fix** xcode 10 build.

## 2.8.0

- **improve** an apns environment checking.
- **improve** updating for an actual token.
- **change** enabling debug logging.
- **fix** main-thread sanity warnings.

## 2.7.0

- **added** expose version number
- **changed** access level for notification service operations.

## 2.6.0

- **changed** API communication
- **fixed** error handling
- **fixed** notification payload model (optional title)

## 2.5.1

- **fixed** compatibility with Swift 5.0.3.
- **fixed** `OptimoveCore` explicit version for other Optimove frameworks.

## 2.5.0

- **added** new API `didReceivePushAuthorization(fromUserNotificationCenter: Bool)`.
- **added** support for `UNAuthorizationStatus.provisional`.
- **added** handling Notification authorization changes on an app lifecycle.
- **BREAKING change** `OptimoveEvent` is now available under the `OptimoveCore` framework instead of the `OptimoveSDK`.

> The Optimove SDK is following _semvar_. Exceptionally, this change is not considered a major release.

## 2.4.0

- **introduced** a new API for working with Apple tokens directly.

## 2.3.0

- **removed** `OptimoveStateListener` – use the SDK directly.
- **added** `OptimoveCore` – a framework for share a code-base between the SDK and the NSE.
- **changed** `OptimoveEvent` – moved to the `OptimoveCore` module.

## 2.2.2

- **fixed** – The realtime race condition issue fixed on the mobile-side by introducing a delay between requests.
- **fixed** – Notification Payload's deep link property changed to optional.

- **introduced** – `OPTIMOVE_RELEASE_VERSION` key used a value for unifying apps version.
- **introduced** – Experimentally Carthage support.

## 2.2.1

- **fixed** – The SDK state listeners never called.

## 2.2.0

- **introduced** – `OPTIMOVE_SDK_ENVIRONMENT` key used for choosing a logging endpoint. The default value is `production`.

## 2.1.0

- Updated Firebase versions.
  - FirebaseDynamicLinks, '4.0.0'
  - FirebaseMessaging, '4.0.2'

## 2.0.2

- **deprecated** – `registerUser(email:userId:)` and exposed `registerUser(sdkId:email)`

## 2.0.1

- Internal bug fixes.
