# DaVinci Collector Implementations

Every collector's full SwiftUI view lives in its `assets/collectors/*.swift.template` file, selected through the capability manifest; this reference covers the behavioral rules those templates encode.

## Generation and registration

Select views from [assets/sdk-capabilities.json](../assets/sdk-capabilities.json); each selected collector needs its view, dispatcher case, imports, products, and dependencies. Multi-select uses `MultiSelectComboBoxView` for `type == "COMBOBOX"` and `MultiSelectCheckBoxView` otherwise. Single-select uses `SingleSelectDropdownView` for `type == "DROPDOWN"` and `SingleSelectRadioView` otherwise. Keep the primary/support-template mappings in the manifest rather than duplicating a separate file list. Every dispatched collector view is attached to `.id(ObjectIdentifier(collector as AnyObject))`, with collection positioning based on enumerated offsets rather than the SDK field key. This resets all view `@State` whenever a fresh collector object arrives.

Unknown collector class names are silently dropped by collector registration, so an unregistered server component does not reach the dispatcher. Module-provided collectors also need their module linked: FIDO needs `PingFido`, Protect needs `PingProtect`, IdP needs its External IdP products, and `MobilePairingCollector` needs `PingOneMFA`. The product must be present even if the collector type is not otherwise imported by app code.

## Submission and validation

- `SubmitCollector` and `FlowCollector`: assign any non-empty value before advancing. The templates assign `"submit"` (`SubmitCollectorView`) and `"action"` (`FlowCollectorView`); the SDK's `actionKey` is `id` whenever `value` is non-empty and `nil` otherwise, so the literal value never needs to equal `id`.
- `Option` has `.label` and `.value` and is not `Hashable`: use `ForEach(collector.options.indices, id: \.self)`.
- `PhoneNumberCollector` uses `.phoneNumber` and `.countryCode`, not `.value`. Show the extension input only when `showExtension` is true and assign the backtick property ``collector.`extension` ``. The SDK payload always includes `extension`, including when it is empty or hidden.
- `MetadataCollector.setResult(_:)` and `setError(code:message:)` set the submission result and make its `actionKey` available. Call one before advancing; do not use a nonexistent `value` property.
- Validated collectors return errors from `validate()`; do not send an invalid user submission to the server.

## Display collectors

### BooleanCollector (`inputType: "BOOLEAN"`)

`appearance` (`.checkbox` or `.switch`), `errorMessage`, and `richContent` are read-only. Only `value` is mutable. A required unchecked collector returns `.required`, or a regex error carrying the supplied error message. Initialize UI state from `collector.value` and update `collector.value` on interaction. Use `RichTextBuilder.build(from:)` when rich content is present. Do not infer a different class name from its checkbox appearance.

### LabelCollector and rich content

`LabelCollector` has plain `content` and optional `richContent`; `BooleanCollector` also has rich content. `RichTextBuilder` parses the SDK-provided `{{token}}` template, replaces known tokens, and treats a replacement as a link only when `type == "link"` and its `href` is a valid HTTP(S) URL. Invalid URLs, non-link replacements, absent replacements, and unterminated tokens remain plain text. Apps cannot construct `RichContent` or its replacements from JSON because the SDK exposes their properties without public initializers; obtain them from the parsed collector.

### ReadOnlyTextCollector

Display `title` only when `titleEnabled` is true, and display `content` as read-only text. It has no editable `value` and returns a nil payload.

### ImageCollector

Validate both `imageUrl` and `hyperlinkUrl` locally, allowing only URLs with an `http` or `https` scheme. Render the first with `AsyncImage` and the second with `Link`; render a placeholder for an absent or invalid image. It returns a nil payload.

### QRCodeCollector

The SDK preserves the raw data URI in `content` and decodes it into optional `imageData`. Build a `UIImage` from that data and display it; show `fallbackText` when present, including when image decoding fails. It returns a nil payload.

## PollingCollector

Consume the collector's `poll()` stream once with `.task(id: ObjectIdentifier(collector))`. The dispatcher must also attach `.id(ObjectIdentifier(collector))` so each fresh form instance gets fresh SwiftUI state and a new polling task. Retain the active `ContinueNode` strongly in the view: `PollingCollector.continueNode` is weak.

Submit automatically only for `.complete`, `.timedOut`, and `.expired`. A simple-poll `.complete(status: "continue")` intentionally advances to a fresh form; this is server-driven continuation, not a client-side timer loop. Do not submit `.continue` progress updates or `.error`. `.error` is terminal: offer **Start a new flow** through the view's `onStart` action. Never resubmit the old cleared collector and never call `poll()` again from `.onAppear` in addition to the task.

The SDK offers no way to cancel the polling producer. In SDK 2.3.0 `poll()` runs in an unstructured `Task` that stream termination does not cancel, and `close()` only clears `value`, so leaving the view stops consumption while challenge-status requests continue until a terminal status or the retry limit. Do not add view-side cancellation that only appears to stop it, and do not call `poll()` a second time on the same collector: that would start a second producer. Stopping it requires an SDK change, such as cancelling the task from the stream's termination handler.

After `next()` or `close()` the old collector value may be cleared. Never read it to construct a retry. On an `ErrorNode`, only `errorNode.input["code"] as? String == "timedOut"` is the recoverable HTTP 4xx path. Show `errorNode.message` and an explicit Retry; do not render `errorNode.continueNode` until the user taps it. For a retained non-polling form, Retry reveals the form so the user can re-enter cleared fields before submitting. If the retained form contains a `PollingCollector`, never render it again: its polling task would immediately submit its exhausted value. Retry starts a new flow instead. Integer `1999`, string `requestTimedOut`, and HTTP 5xx responses remain terminal; their Retry action may start a new flow, never resubmit the old collector.

## MetadataCollector

The metadata payload is an opaque `[String: Any]` selected by the server connector. Invoke the on-device SDK appropriate to that payload, then call `setResult(_:)` for its actual result or `setError(code:message:)` for its error branch before calling next. The Standard template shows an **SDK Integration Required** state and never fabricates a result. The generic Next button is hidden because it would submit with no result, so the view's only action is an explicit **Continue without the integration** button: it calls `setError(code:message:)` with `SDK_INTEGRATION_UNAVAILABLE` and then `onNext`, which routes the connector's client-error branch instead of stranding the user on the form. Replace that state only with a connector-specific real integration; do not infer result keys from the payload or add simulated success.

## MobilePairingCollector

Link `PingOneMFA`, which in turn links the public `pingone-mobile-sdk-ios` / `PingOneSDK` dependency. Require the user to select the environment's geographic region, then call `await PingOneMFA.initialize(geo:)` with that exact selection before `await collector.collect()`; never silently substitute North America or another region. A successful or failed `collect()` records the outcome for the next form submission. Initialization failure has no outcome and therefore offers only region correction/retry or explicit cancellation, not Continue. For explicit cancellation, call the SDK's `collector.cancel(message:)`, which records an error payload, and advance only on that user intent. There is no `actionKey` property to set.

Initialization is an integration requirement; do not add a fictional local "enforcement" guard. `ContinueNode.close()` calls `close()` on every Closeable collector when the workflow advances, so never call it from app code before that submission consumed the payload. `cancel(message:)` preserves a user-cancellation payload; it does not itself abort in-flight native work.

## FIDO collectors

DaVinci registration uses `collector.register(window:)` without `deviceName:`. Authentication uses `collector.authenticate(window:)`. When `isAutomatic` is true, launch once per collector object identity with a state guard and `.task(id: ObjectIdentifier(collector))`; the dispatcher-level object identity resets `hasLaunched` for a fresh object. Do not start another authorization controller while one is in flight. Success advances. In both automatic and button/manual modes, an SDK ceremony failure displays an error, offers **Try again** and an explicit **Continue**, and preserves the error `actionKey` produced by the collector. A local presentation failure with no SDK `errorCode` does not offer Continue. Never silently advance or automatically resubmit after failure.

## Device collectors and option decoding

`Device` uses `.title`, not `.name`, and is not `Hashable`; iterate `Array(collector.devices.enumerated())` with `id: \.offset`. Registration and authentication set `collector.value = device` before the explicit next action. If decoding any device option fails, the SDK's `Device.populateDevices` catches the error and returns an empty array, so a single malformed option can make the whole list empty.

## DaVinci device approval

The DaVinci device-approval start overload associates a browser approval with its original OIDC authorization request:

```swift
if let url = URL(string: verificationUriComplete) {
    let node = await daVinci.start { options in
        options.verificationUriComplete = url
    }
    // Render node normally.
}
```

DaVinci performs no URL validation here beyond optional URL construction; it extracts and consumes `user_code` internally. This is distinct from `OidcDeviceClient`, which implements the full RFC 8628 device-authorization grant and owns device authorization and polling.

## Validation and configuration gotchas

- Regex validation uses `NSRegularExpression.firstMatch` over the entire string range without adding anchors. It is therefore an **unanchored substring match**, not an implicit whole-string match. This describes current SDK behavior and is not a new behavior claim for 2.3.0; use server regex anchors when whole-string matching is required.
- Password collectors support local `passwordPolicy()` validation and failed-policy reporting; this capability has existed since SDK 2.1.0, not just 2.3.0.
- When both `PingDavinci` and `PingJourney` are imported, qualify module configuration as `PingDavinci.OidcModule.config` or `PingJourney.OidcModule.config`. Use `PingOidc.OidcModule.config` for OIDC Web. The unqualified name is ambiguous because each module declares its own type.

## Session lifecycle

Retrieve the user with `daVinciUser()`, fetch profile data with `user.userinfo(cache:)`, and use `await user.logout()` for sign-out. `logout()` removes the cached user and calls `signOff()`, which revokes the stored access token and includes its ID token hint when ending the browser session.
