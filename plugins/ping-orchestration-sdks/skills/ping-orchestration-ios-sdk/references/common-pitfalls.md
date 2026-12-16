# Common Pitfalls

| Symptom | Likely cause |
|---|---|
| `cannot find type 'Callback' in scope` | Missing `import PingJourneyPlugin` |
| `cannot find type 'Collector' in scope` | Missing `import PingDavinciPlugin` |
| `cannot find type 'ContinueNode' / 'SuccessNode'` | Missing `import PingOrchestrate` |
| `use of protocol 'Callback' as a type must be written 'any Callback'` | Swift 6 existential syntax |
| `cannot use optional chaining on non-optional value of type 'any Error'` | `FailureNode.cause` is non-optional — remove the `?` |
| `'appendInterpolation' is deprecated` on `\(value)` where value is `Any` | Use `String(describing: value)` |
| `result of call to 'signOff()' is unused` | Use `_ = await journey.signOff()` |
| `type 'any Node' cannot conform to 'Equatable'` | Use a Bool flag instead of `.onChange(of: node)` |
| `'Observable()' is only available in iOS 17.0 or newer` | `IPHONEOS_DEPLOYMENT_TARGET = 16.0` in xcconfig — bump to `18.0` |
| `cannot find 'UserDefaults' in scope` inside `@Observable` | Missing `import Foundation` |
| Tokens overwritten between Journey instances | Each needs a unique `account` string on `KeychainStorage<Token>` |
| Social IdP redirect not handled | Missing `onOpenURL` → `OpenURLMonitor.shared.handleOpenURL` |
| Browser opens but a custom-scheme redirect never returns | Register the custom scheme through generated Info settings; Safari/native modes also require `onOpenURL` → `OpenURLMonitor` |
| HTTPS redirect never returns | Auth sessions need `webcredentials:<host>` and iOS 17.4+; Safari/native need `applinks:<host>` and `OpenURLMonitor` — verify Universal Link association and delivery |
| `BrowserError.httpsCallbackUnsupportedOS` | Auth-session HTTPS callbacks require iOS 17.4+ / macOS 14.4+; use a custom scheme or Safari/native Universal Link on older systems |
| `BrowserError.invalidHTTPSRedirectConfiguration` | HTTPS redirect has no usable host |
| HTTPS callback reaches a different redirect | Safari/native `OpenURLMonitor` matches **scheme only**, not host/path; retain OAuth state validation |
| `error: expected to find '=' in macro condition` at xcconfig | Used `INFOPLIST_KEY_CFBundleURLTypes[0]...` bracket syntax — register URL schemes in the supplemental `<AppName>-Info.plist` instead |
| Build succeeds but a URL scheme, `GIDClientID`, or `FacebookAppID` is missing from the built `Info.plist` | Set through `INFOPLIST_KEY_*`, which only honors Xcode's documented keys — put arrays and provider keys in the supplemental plist and run the Step G Info.plist check |
| `error: Multiple commands produce Info.plist` | A file named `Info.plist` inside a synchronized folder (`<AppName>/`, or `Config/` in the XcodeBuildMCP scaffold) is copied as a resource and collides with the generated one — delete it; supplemental keys belong in `<AppName>-Info.plist` at the project root |
| `authorize()` returns `.failure(.authorizeError)` immediately | Check redirect registration and browser setup, then inspect the cause for `OAuthAuthorizationError` or `BrowserError` |
| `nativeBrowserApp` remains in progress after a manual return without a callback | Call `BrowserLauncher.currentBrowser.handleAppActivation()` on scene-active |
| `cannot find 'OpenURLMonitor' / 'BrowserLauncher' in scope` | Missing `import PingBrowser` (only where conditional browser handling is retained) |
| `Authorization code not found` with `#code=...` | The SDK extracts codes from the query only; use query response mode — fragment error fields are supported, fragment codes are not |
| `OidcError.configurationError` | Set a usable `discoveryEndpoint` or explicit `openId`; JSON without discovery needs non-blank `openId.tokenEndpoint` |
| Malformed JSON `authorizationDetails` | Use an array of objects with string `type`; numeric values map to `AuthorizationDetailValue.double`, not `.int` |
| `cannot find type 'UITextContentType'` in Theme.swift | Missing `import UIKit` |
| `Unable to find a device matching ... iPhone 16` | Hardcoded simulator name — detect dynamically via `xcrun simctl list devices` (see [assets/project-scaffolding.md](../assets/project-scaffolding.md) Step G) |
| `Missing package product '<AppName>Feature'` | Cleanup script missed occurrences — run `grep -n <AppName>Feature project.pbxproj` and delete all matches |
| `undefined method 'objects'` in Ruby script | Use `project.objects.each`, not `project.root_object.objects` |
| DaVinci: `actionKey` and `eventType` missing from POST body | Set Submit/Flow `value` to any non-empty value before `next()`; `actionKey` is the collector `id` |
| DaVinci: required Boolean passes while unchecked | `BooleanCollector` (`inputType: "BOOLEAN"`) validates `value`; `appearance`, `errorMessage`, and `richContent` are read-only |
| DaVinci: polling advances forever or progress submits | Consume one `poll()` stream per `ObjectIdentifier(collector)`; submit only `.complete`, `.timedOut`, and `.expired`, never `.continue` or `.error` |
| DaVinci: polling retry sends an empty old value | Only HTTP 4xx `ErrorNode.input["code"] == "timedOut"` is recoverable; use its retained `continueNode`, re-enter values after explicit Retry, and never resubmit old state automatically |
| DaVinci: mobile pairing type is never rendered | Link `PingOneMFA` and its public PingOne Mobile SDK dependency; unknown/unregistered collector classes are dropped before rendering |
| DaVinci: metadata never advances | Run on-device work, then call `setResult(_:)` or `setError(code:message:)` before next; there is no `value` property |
| DaVinci: rich text links respond to invalid schemes | Link only valid HTTP(S) replacement anchors; preserve replacement text as a plain fallback |
| DaVinci: expected device choices disappear | Any option decode failure makes `Device.populateDevices` return an empty list |
| DaVinci: `ForEach requires Option to conform to Hashable` | Use `ForEach(collector.options.indices, id: \.self)` |
| DaVinci: `PhoneNumberCollector has no member 'value'` | Use `.phoneNumber` not `.value` |
| DaVinci: `ProtectCollector has no member 'start'` | Use `await collector.collect()` not `.start()` |
| DaVinci: automatic FIDO launches repeatedly or failure disappears | Launch once per collector identity; show Try again/Continue on failure and preserve the error `actionKey`; never auto-resubmit |
| DaVinci: regex accepted a partial value | Matching is an unanchored substring search; add server regex anchors for whole-string matching (not a new 2.3 behavior) |
| DaVinci: password-policy behavior treated as a 2.3 addition | Local password-policy validation and failed-policy reporting have existed since 2.1.0 |
| DaVinci/OIDC module import is ambiguous | Qualify `PingDavinci.OidcModule`, `PingJourney.OidcModule`, or `PingOidc.OidcModule` when multiple modules are imported |
| DaVinci: `extra argument 'deviceName'` on `FidoRegistrationCollector` | DaVinci variant takes only `window:` — no `deviceName:` |
| DaVinci: `DeviceRegistrationCollector has no member 'register'` | Set `collector.value = device` then call `onNext()` |
| DaVinci: `Device has no member 'name'` | Use `device.title`, not `.name` |
| Journey: `ValidatedUsernameCallback has no member 'value'` | Use `.username` |
| Journey: `ConfirmationCallback has no member 'value'` | Use `.selectedIndex: Int?`; buttons array is `.options` not `.choices` |
| Journey: `TermsAndConditionsCallback has no member 'accept'` | Use `.accepted` |
| Journey: `KbaCreateCallback has no member 'answer'` | Use `.selectedAnswer` |
| Journey: `SelectIdpCallback has no member 'setProvider'` | Assign `.value = provider.provider` directly |
| Journey: errors flow forward after a FIDO call or a modal ceremony never advances | Switch over the `Result`: advance on success, expose failure with explicit retry/Continue rather than an unconditional `onNext()` |
| Journey: a suspended message hits the generic text view | Dispatch `SuspendedTextOutputCallback` before its superclass `TextOutputCallback`; keep the enumerated callback offsets for view identity |
| Journey: device profile advances after a failed collection | Check `collect(configBlock:)`'s result and retry; failure does not write a client-error payload. Link `PingDeviceProfile` explicitly |
| Journey: submit-button text or page footer is empty | Inspect the raw `input["stage"]` JSON string; derived localized fields need a localized dictionary with a resolvable translation |
| Journey: cannot retry an `ErrorNode` with DaVinci `.continueNode` | Retain the last Journey `ContinueNode` in the view model; reveal it only when the user chooses Retry |
| Journey: investigating Conditional UI on the DaVinci callback | Conditional `authenticateWithAutoFill(window:)` belongs to low-level Fido and Journey; see `fido-advanced.md` |
| MFA: `PushNotification` is ambiguous or cannot be qualified by the class | Use the SDK's `MFAPushNotification` alias for MFA and `PingPush.PushNotification` for AM |
| MFA: PingOne MFA payloads fail with Swift 6 sending diagnostics | Use the sample's local read-only `nonisolated(unsafe)` snapshot; never use it to share mutable payloads between tasks |
| Push: an `async throws` cleanup call fails to compile | `OathClient.close()` needs `try await`; `PushClient.close()` is async non-throwing |
| Device Client: repository gets an unowned-client crash | Keep one strong `DeviceClient` instance alive while using its five repositories |
| SPM: `Type checking error: got 'XCSwiftPackageProductDependency' for attribute 'fileRef'` | Use `build_file.product_ref = dep`, not `build_file.file_ref = dep` |
| SPM: `Couldn't get the list of tags for … cannot use bare repository (safe.bareRepository is 'explicit')` | Claude Code harness injects `GIT_CONFIG_*` env vars that make git treat all repos as bare. Workaround: `env -u GIT_CONFIG_COUNT -u GIT_CONFIG_KEY_0 -u GIT_CONFIG_VALUE_0 xcodebuild -resolvePackageDependencies -workspace <App>.xcworkspace -scheme <App>`. Also purge the poisoned cache: `rm -rf ~/Library/Caches/org.swift.swiftpm/repositories/* && rm -rf <DerivedData>/SourcePackages` then re-resolve. |
| `FBSOpenApplicationServiceErrorDomain` on test | Simulator in bad state — run `xcrun simctl shutdown all` |
