# FIDO, device approval, and device modules

Use this reference for passkey Conditional UI, the distinction between Journey and DaVinci passkeys, and the Journey device-approval entry points. The default callback views work for an ordinary modal ceremony; adapt the patterns below when an app needs the advanced behavior.

## Journey Conditional UI

`FidoAuthenticationCallback` exposes `isConditionalMediationRequested` and `isManualButtonEnabled`. The latter defaults to `true` when the server omits it. When Conditional UI is requested, start `authenticateWithAutoFill(window:)` from the view's structured-concurrency task; the SDK cancels the listener when that task is cancelled. Call `callback.cancel()` explicitly on teardown when the view is not using a cancellation-aware task for the ceremony.

A username text field used for autofill must use `.textContentType(.username)`. Wire this to the actual `NameCallback`/`ValidatedUsernameCallback` field on the same node, not a separate FIDO-owned username that leaves the real callback empty. When `isManualButtonEnabled` is true, provide the manual button as well; outside Conditional UI the button remains available regardless of that flag. A manual selection supersedes the passive listener: cancel the listener and its task before calling the modal `authenticate(window:)`. When the node also has username/password callbacks, generic Next remains available for password fallback.

Do not allow a new callback to reuse the same living ceremony task: key its task by `ObjectIdentifier(callback)`. The Authentication template does this, while retaining the normal enumerated callback identity. The Authentication template uses `onDisappear` to cancel its task and callback before the next node appears.

```swift
@MainActor
func authenticatePasskey(window: ASPresentationAnchor) async {
    switch await callback.authenticateWithAutoFill(window: window) {
    case .success:
        onNext()
    case .failure(let error):
        if case FidoError.canceled = error {
            // A cancelled/superseded passive listener must not advance or show an error.
            return
        }
        errorMessage = error.localizedDescription
    }
}
```

Advance only on `.success`. In Conditional UI mode, a cancellation-shaped error — `FidoError.canceled` or native `ASAuthorizationError.canceled` — is silent and does not write a WebAuthn error into the hidden outcome callback. With a modal, button-triggered ceremony, the same cancellations still produce the `NotAllowedError` outcome. Display that failure without advancing so the already-written server error can be submitted only by deliberate user action, and only when the SDK returned that failure. A failure raised before the ceremony starts, such as no active window, writes no outcome, so offer Try again alone.

Try again must start a ceremony the node exposes. When `isConditionalMediationRequested` is true and `isManualButtonEnabled` is false, restart `authenticateWithAutoFill(window:)` instead of a modal `authenticate(window:preferImmediatelyAvailableCredentials:)`; in every other case a retry is modal. A ceremony that a retry supersedes completes with `FidoError.canceled` (on the modal path the SDK reports it like any other failure), so ignore results from a cancelled `Task` rather than restoring a stale error and Continue while the new ceremony runs.

## Authentication signatures

Journey authentication and registration return `Result<[String: Any], Error>`:

```swift
let result = await callback.authenticate(
    window: window,
    preferImmediatelyAvailableCredentials: false
)

let registrationResult = await callback.register(deviceName: deviceName, window: window)
```

Set `preferImmediatelyAvailableCredentials` to `true` only when the app deliberately restricts the ceremony to passkeys already on the device and omits the QR/nearby-device fallback. The default is `false`. Journey registration accepts a device name; DaVinci registration does not.

## User ID encoding

`FidoUserIDEncoding` has `.utf8` and `.base64`. The low-level `Fido.register(options:window:userIDEncoding:logger:completion:)` defaults to `.utf8`; Journey also uses this encoding and offers no encoding parameter on its callback wrapper. DaVinci registration passes `.base64` explicitly. Both alphabets and padded or unpadded base64 are accepted.

The authenticator's user ID cannot change after registration. If old DaVinci passkeys were created by reading raw bytes as ordinary text, re-register them with the correct `.base64` encoding; account or relying-party recovery may also be required.

```swift
Fido.shared.register(
    options: options,
    window: window,
    userIDEncoding: .utf8,
    logger: LogManager.logger
) { result in
    // Handle the Result; start another ceremony only after this one finishes.
}
```

## Credential byte arrays

Server credential ID bytes may use signed values `-128...127` or unsigned values `0...255`; both map to the same byte. Out-of-range values now surface as decoding errors when the lower-level client decodes the transformed options instead of trapping while narrowing the integer. Do not preprocess bad values with `Int8` unless `truncatingIfNeeded` semantics are explicitly desired — that would silently change the credential ID.

`allowCredentials` is strict. A malformed ID causes the lower-level FIDO client to reject the options before a ceremony. `excludeCredentials` remains lenient: an unusable exclusion entry does not have the same allow-list filtering effect. Always check the returned `Result` before advancing the Journey; do not confuse parsing a callback with completing a credential ceremony.

## Device profile and binding

Link `PingDeviceProfile` explicitly when the server uses a Device Profile Collector node. It is not a transitive `PingJourney` dependency. Wait for `collect(configBlock:)` and inspect its `Result<[String: any Sendable], Error>`. A failure does **not** write the client-error payload; advancing cannot substitute an error value for a successful profile. Offer retry and do not call `next()` after failure.

`PlatformCollector(includeModelName: true)` opts in to resolving a commercial device name. The default is `false`; retaining default collectors is appropriate unless the server matching policy needs that value. Custom collectors can be supplied via `DeviceProfileConfig.collectors`.

```swift
let result = await callback.collect { config in
    config.collectors = [
        PlatformCollector(includeModelName: true),
        // Retain any additional collectors the journey actually requires.
    ]
}
```

`DeviceBindingConfig.logger` is optional. Journey seeds it from the flow logger if the app leaves it nil. Set it explicitly when binding is driven without that Journey context:

```swift
let result = await bindingCallback.bind { config in
    config.logger = LogManager.logger
}
```

## Device approval and backchannel entry points

### `start(_:configure:)`

Pass a `verificationUriComplete` when this device is approving another device's RFC 8628 authorization request. Journey rejects a non-HTTPS URL, a host mismatch, or a port mismatch from `JourneyConfig.serverUrl` before making an authenticate request. Rejection returns `FailureNode` with status 400 and no change to previous workflow state.

```swift
let node = await journey.start("Login") { options in
    options.verificationUriComplete = approvalURL
}
```

### `resume(_:configure:)`

`resume` requires a URL with a `suspendedId` query item and otherwise returns `FailureNode`. It preserves an approval URL left by a previously started approval flow, so a suspended approval can complete:

```swift
let node = await journey.resume(resumeURL) { options in
    options.noSession = false
}
```

Display the suspended callback's message and resume only after the user has completed the out-of-band step — for example, after an email link opens the app or they explicitly tap Continue. Do not invent a timeout/polling loop around the suspended callback. A link that cold-starts the app arrives before any `ContinueNode` exists, so surface it with an explicit resume action outside the node-specific view.

### `start(backchannelUri:configure:)`

Use the `redirectUri` from AM's back-channel initialization for transaction authorization. Its host must match `JourneyConfig.serverUrl`; both `authIndexType` and `authIndexValue` query parameters must be present. The path is not used for routing. This entry point discards any pending device-approval URL because backchannel and approval are distinct flows. Invalid input returns `FailureNode`.

The three entry points belong to Journey (`Journey` is a typealias). DaVinci's approval API starts differently with `verificationUriComplete` in its own start options; use the DaVinci collector reference for that flow.

## Scope

Conditional UI is available on the low-level `Fido` client and Journey `FidoAuthenticationCallback`. **DaVinci does not provide `authenticateWithAutoFill` in SDK 2.3.0.** Its collectors still support the normal modal ceremony and `preferImmediatelyAvailableCredentials`.

No Conditional UI or passkey ceremony is proven merely by compiling these examples: it requires the correct server payload and physical-device behavior.
