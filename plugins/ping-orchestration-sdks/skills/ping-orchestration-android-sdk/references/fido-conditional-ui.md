# Android 15+ FIDO conditional UI

Conditional mediation shows passkeys in the username field's autofill suggestions instead of immediately opening a modal credential picker. Android Orchestration SDK **2.3.0** exposes this for **Journey** `FidoAuthenticationCallback` and for apps using the selected **low-level `FidoClient`** API.

It does **not** expose a public conditional/pending API on DaVinci `FidoAuthenticationCollector` in 2.3.0. Keep the existing modal `collector.authenticate()` flow for DaVinci; do not invent pending properties, conditional flags, or Compose modifiers for that collector.

## Device, server, and dependency prerequisites

- `com.pingidentity.fido.isConditionalMediationSupported` is true on Android 15 / API 35 and later, or API 34 with `PREVIEW_SDK_INT > 0`. On older production devices, pending requests can be attached to a View but the OS does not deliver suggestions; `pendingAuthenticate` fails with `GetCredentialUnsupportedException`.
- Use Android Credential Manager with discoverable credentials. Pending conditional requests always use Credential Manager even if auto-detection or `useFido2ApiClient = true` would select Google Play Services FIDO2. GMS FIDO2 has no conditional-mediation surface.
- For the Credential Manager path on API 33 and older, declare `androidx.credentials:credentials-play-services-auth:1.6.0`. This bridge supports the modal path on those devices; it does not relax the conditional-UI OS gate. Use the same version catalog entry in generated apps, for example `implementation(libs.androidx.credentials.play.services.auth)`.
- Configure the RP ID/origin, Digital Asset Links association, app signing fingerprint, and a compatible credential provider normally. A pending request does not guarantee that a matching passkey or suggestion exists.
- In Journey, confirm that the server marks the actual target `NameCallback` with `autocompleteValues` containing `"username"` and `"webauthn"`. Do not attach a discoverable-credential request to an arbitrary password field or a separate invented username field.

## Journey callback API

`com.pingidentity.fido.journey.FidoAuthenticationCallback` exposes:

```kotlin
lateinit var publicKeyCredentialRequestOptions: JsonObject // private setter
var isConditionalMediationRequested: Boolean              // private setter; false when absent
var manualButtonEnabled: Boolean                          // private setter; true when absent

suspend fun authenticate(
    block: FidoAuthenticateCustomizer.() -> Unit = {},
): Result<JsonObject>

fun pendingAuthenticate(
    block: FidoAuthenticateCustomizer.() -> Unit = {},
): Result<FidoPendingAuthentication>
```

`isConditionalMediationRequested` is true when the server payload has `mediation = "conditional"` or `conditional = true`. Check both this flag and `isConditionalMediationSupported` before creating a pending request. `manualButtonEnabled` reflects the server's Authentication Button setting. In working conditional mediation, show the modal button only when this flag is true; outside conditional mediation, retain the ordinary modal route. The degraded-mode retry exception is defined under [No usable pending request](#no-usable-pending-request).

`pendingAuthenticate` is **not** suspend: it constructs and returns a pending request synchronously. Attach that request to the marked View and separately await the ceremony. Always specify `useFido2ApiClient = false` in the modal fallback for the same discoverable-passkey flow; pending creation forces Credential Manager regardless of that setting.

```kotlin
callback.pendingAuthenticate { useFido2ApiClient = false }
    .onSuccess { pending ->
        usernameView.pendingGetCredentialRequest = pending.request
        lifecycleScope.launch {
            val result = pending.await()
            // Handle success/cancellation without logging the assertion.
        }
    }
```

The Journey callback observes successful delivery internally and writes the Journey WebAuthn outcome even if the app never calls `await()`. The app still needs `await()` to know when to advance its UI. Call the normal `ContinueNode.next()` path **once, only after a successful pending or modal result**. Never call it just because a pending request was attached, suggestions were dismissed, or a ceremony was cancelled/superseded.

Starting either `pendingAuthenticate` or `authenticate` supersedes the callback's previous pending ceremony. The callback deliberately has no framework-driven close callback: application UI must cancel and detach its current pending request when the screen exits.

## Pending request contract

`com.pingidentity.fido.FidoPendingAuthentication` exposes:

```kotlin
val request: PendingGetCredentialRequest
suspend fun await(): Result<JsonObject>
fun cancel()
```

- `request` is attached with the androidx View extension `view.pendingGetCredentialRequest = pending.request`. This API is **View-only**; there is no released pure-Compose `Modifier` equivalent. In Compose, wrap the username `EditText` in `AndroidView`.
- `await()` returns the assertion as a `JsonObject`, with the same shape as modal `authenticate()`. For low-level integrations, handle that assertion explicitly; do not print or log it.
- Multiple callers may await the same pending object; all receive the same result. Re-await after completion returns the completed result. Prefer one lifecycle-owned awaiter per screen to make single advancement obvious.
- Dismissing suggestions or backing out produces **no androidx response callback**. `await()` remains suspended; this is non-completion, not an authentication failure. Keep an enabled modal fallback when the server permits it.
- `cancel()` completes current and future awaiters with `Result.failure(FidoPendingAuthenticationCancelledException(CANCELLED, ...))`. If a response already won completion, cancel is a no-op.
- `FidoPendingAuthenticationCancelledException` deliberately is not a coroutine `CancellationException`. Check `reason` for `CANCELLED` or `SUPERSEDED`; treat both as teardown/control flow and do not display a failed authentication message or advance Journey.
- `SUPERSEDED` can be returned directly by Journey `pendingAuthenticate` if a newer ceremony won while this request was being built. Do not attach or report that stale request. A newer modal/pending ceremony owns the node.
- Cancelling does not detach the View request. Clear `view.pendingGetCredentialRequest = null` as well as calling `cancel()` during replacement and disposal.

Coroutine cancellation and pending cancellation are distinct: leaving an awaiting coroutine scope stops that waiter, but does not by itself detach the View or cancel the pending object for other awaiters. Perform both forms of cleanup.

## Refocus and manual re-arming

An autofill session can end when suggestions or biometric UI are dismissed. Re-focusing a field may therefore be ignored by `AutofillManager`. Request a fresh autofill session whenever the marked field gains focus:

```kotlin
usernameView.setOnFocusChangeListener { view, hasFocus ->
    if (hasFocus) {
        view.context.getSystemService(AutofillManager::class.java)?.requestAutofill(view)
    }
}
```

This re-arms the request already attached to the View; it does not recreate the server challenge. After a modal attempt, detachment/replacement, or another action that supersedes a pending ceremony, create and attach a fresh pending request when appropriate. Dismissal alone should not create a tight loop of pending requests.

## No usable pending request

When the server requested conditional mediation but `manualButtonEnabled=false`, an unsupported OS, a missing username/webauthn-marked target, pending-setup failure, or non-cancellation `pending.await()` failure would otherwise leave no authentication action (and this callback hides the parent's ordinary Next button). In that case make **one lifecycle-owned automatic modal attempt** with `authenticate { useFido2ApiClient = false }`. Disable duplicate starts while it runs and ignore late results after disposal/replacement. Pending-result failures include a non-public-key credential or malformed assertion JSON; if the one automatic attempt was already used, expose the retry action instead of starting another automatic attempt.

If that automatic attempt fails or is cancelled, do not submit the error outcome and do not retry automatically. Stay on the node and expose a user-initiated **Retry passkey** action. Every failed explicit retry returns to that same action; only success advances Journey once. This retry is a degraded-mode exception to the normal `manualButtonEnabled` gating: without it the user is stranded after the sole recovery attempt. It does not create a modal button while a usable pending request is merely dismissed, nor enable automatic or repeated modal ceremonies.

Dismissed suggestions after a usable request was established do not enter this fallback: `await()` remains suspended and refocus/manual re-arming applies. Only a completed, non-cancellation `Result.failure` triggers the awaiting-request recovery above; coroutine cancellation and pending `CANCELLED` do not. Pending `CANCELLED`/`SUPERSEDED` during setup also does not trigger fallback because a newer ceremony owns the node. When `manualButtonEnabled=true`, an awaiting-request failure leaves the existing visible manual modal action available and does not start an automatic modal.

## Low-level `FidoClient`

The released low-level signature is also synchronous:

```kotlin
// Member of FidoClient (not an extension function):
fun pendingAuthenticate(
    input: JsonObject,
    block: FidoAuthenticateCustomizer.() -> Unit = {},
): Result<FidoPendingAuthentication>
```

Pass WebAuthn-compatible `publicKeyCredentialRequestOptions`. The same `onGetPublicKeyCredentialOption` and `onGetCredentialRequest` customizers as modal Credential Manager authentication apply. The low-level client returns the assertion but does not know or advance a Journey/DaVinci workflow; the caller owns result mapping, navigation, one-current-request state, View detachment, and pending cancellation. Consume it from lifecycle-owned coroutines rather than detached scopes.

## Complete Journey integration template

For **Journey only**, use [FidoConditionalAuthentication.kt.template](../assets/FidoConditionalAuthentication.kt.template). It keys UI state to the callback, uses a View-backed marked username field, limits the screen to one pending request and one modal job, re-arms autofill on focus, cancels/detaches on replacement and disposal, ignores cancellation/supersession, applies the one-shot automatic degraded-mode fallback plus explicit retry described above, and prevents duplicate `onNext` calls. Low-level integrations use only the preceding `FidoClient` section and map results themselves; this template imports Journey callbacks and advances a Journey node.

Review substitutions before use: the screen owns the actual `ContinueNode.next()` callback, and the parent routes the marked `NameCallback` plus `FidoAuthenticationCallback` from the same node into this template. Do not additionally auto-launch `authenticate()` from a generic callback renderer.
