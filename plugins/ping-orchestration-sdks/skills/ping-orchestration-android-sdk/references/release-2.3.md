# Android SDK 2.3.0 release and upgrade guide

This matrix covers every **Added**, **Fixed**, and **Changed** entry in the Android SDK 2.3.0 changelog. Behavior below is verified against the `2.3.0` tag. Later Unreleased changes are intentionally excluded.

| Changelog entry | Released integration impact | Detailed guidance |
|---|---|---|
| **Added — conditional UI (autofill with passkeys) for FIDO authentication on Android 15+** | Journey and low-level `FidoClient` can attach a Credential Manager pending request to the server-marked username View. Retain modal recovery and lifecycle-owned cleanup. DaVinci has no public conditional/pending collector API in 2.3.0. | [Conditional UI prerequisites, APIs, and lifecycle](fido-conditional-ui.md); [Journey template](../assets/FidoConditionalAuthentication.kt.template) |
| **Added — RFC 9396 Rich Authorization Requests (RAR)** | Configure typed authorization details module-wide or per `OidcWebClient.authorize` call, use PAR when supported, and read granted details from `Token`. Separate storage to retain normal and RAR tokens independently. Journey supports module-level details only. | [RAR reference](oidc-rar.md); [dual-token template](../assets/OidcRar.kt.template) |
| **Fixed — OIDC state validation, secure PKCE, query-or-fragment callbacks, and server OAuth errors** | Rely on SDK-generated state/PKCE and callback processing. Missing/mismatched state now fails with `AuthorizeException`, not `IllegalStateException`; OAuth error redirects are surfaced in that exception. See [OIDC callback/security upgrade](#oidc-callback-and-security-upgrade). | [Common OIDC upgrade mistakes](common-mistakes.md) |
| **Fixed — `PushNotification.expired` uses server `sentAt`** | Expiry starts at valid server send time, with local `createdAt` only as fallback for missing/invalid input. Do not replace this with unconditional local-time calculation. | [Push expiry](#push-expiry) |
| **Fixed — DaVinci phone prefill reset `extensionLabel`** | Prefill now retains field metadata and also restores `countryCode`, `phoneNumber`, and `extension`. Keep `extensionLabel` for display after applying `formData`. | [Phone collector prefill](#phone-collector-prefill) |
| **Fixed — commons-codec CVE-2026-119078** | Release catalog/pins use `commons-codec:1.23.0`; the lint build classpath and the versions shipped by OATH/Push are covered. Upgrade the Ping SDK rather than adding a universal consumer pin. | [Dependency/security changes](#dependency-and-security-changes) |
| **Fixed — Bouncy Castle CVE-2026-103605** | `bcprov-jdk18on`, `bcpkix-jdk18on`, and `bcutil-jdk18on` are 1.87 in 2.3.0. These are build-toolchain pins; upgrade normally rather than forcing them in every app. | [Dependency/security changes](#dependency-and-security-changes) |
| **Fixed — `ErrorNode.details()` threw for missing expected fields** | Decodable entries are returned; malformed entries are skipped. Empty/missing details or no usable entries return an empty list, so no `MissingFieldException` catch is needed for ordinary payload variation. | [DaVinci error details](#davinci-error-details) |
| **Changed — standardized Recognize errors** | Branch on shared `code`, `name`, or `SharedErrorCode`, not native Keyless values. Native `sdkCode` remains diagnostic only. Journey error values now use the shared name/code. | [Recognize error migration](#recognize-error-migration); [common error-handling mistakes](common-mistakes.md) |
| **Changed — Ping Signals 5.4.1 and `compileSdk` 37** | `protect` resolves Signals `com.pingidentity.signals:android-sdk:5.4.1`; generated apps target the release baseline `compileSdk = 37` (`targetSdk = 37`, `minSdk = 29`). | [Toolchain and dependency baseline](#toolchain-and-dependency-baseline) |

## OIDC callback and security upgrade

- The browser flow generates 32 bytes of random state with `SecureRandom` and validates the returned state before trusting the response. PKCE uses a 64-byte `SecureRandom` verifier and an S256 challenge. Do not add caller-supplied weak random values, disable validation, or carry forward a custom state/PKCE workaround.
- Authorization code and OAuth error values are read from the URI query first and its query-formatted fragment second. Keep the manifest redirect filter, but do not add custom application parsing to make fragment responses work.
- Missing, mismatched, or unrecorded expected state fails authorization with `com.pingidentity.oidc.exception.AuthorizeException`. A server `error` redirect also becomes `AuthorizeException`, including available `error_description` and `error_uri` in its message. Handle the failure without logging the callback URI, state values, or server response.

## Push expiry

`PushNotification.expired` subtracts `sentAt` (server epoch milliseconds) from the current device time and compares the elapsed interval with `ttl` seconds. If server input is missing, non-numeric, non-finite, zero, or negative, `sentAt` is absent and expiry falls back to local `createdAt`. A future `sentAt` reads as not expired; clock skew remains possible and the server is authoritative.

## Phone collector prefill

`PhoneNumberCollector` exposes `showExtension`, `extensionLabel`, mutable `countryCode`, `phoneNumber`, and `extension`. Prefill updates number fields without clearing the label parsed from the field definition. Render `extensionLabel` and extension input according to `showExtension`; submit all three payload fields (`countryCode`, `phoneNumber`, `extension`) when country code and phone number are present.

## Dependency and security changes

The 2.3.0 catalog sets commons-codec to **1.23.0** and all three Bouncy Castle libraries to **1.87**. Commons-codec is forced on both build and project configurations because the Android lint toolchain consumes it and OATH/Push declare it as a shipped dependency. Bouncy Castle is a build-toolchain/lint concern in this release, not a required new direct dependency for each application. Do not copy repository-wide security `force` blocks into an app solely to consume 2.3.0.

## DaVinci error details

`ErrorNode.details()` returns every entry that decodes to `Detail` and skips malformed entries. Missing or empty `details`, and an array containing no decodable entries, produce `emptyList()`. A partially valid array therefore still provides its valid details. Handle an empty list normally; do not catch `MissingFieldException` as the expected control flow.

## Recognize error migration

Branch on shared values, for example `error.name == SharedErrorCode.CORE_USER_NOT_ENROLLED.name` or `error.code == SharedErrorCode.CORE_USER_NOT_ENROLLED.code`. The public constructor shape, when construction is genuinely needed, is:

```kotlin
RecognizeException(
    code: Int,
    name: String? = null,
    message: String,
    sdkCode: Int? = null,
    debuggingInfo: Map<String, String>,
    cause: Throwable? = null,
)
```

`sdkCode` preserves the original native Keyless code for diagnostics; it is not a stable app-routing value. Journey automatically reports shared `name` in `clientError` and shared `code` in `clientErrorCode`. Errors without a shared name fall back to `SDK_ERROR` / 1000 in Journey. Do not log `debuggingInfo` or message/server payloads indiscriminately because they can contain diagnostic or user data.

## Toolchain and dependency baseline

The release catalog uses `compileSdk = 37`, `targetSdk = 37`, `minSdk = 29`, Ping Signals **5.4.1**, AGP **9.2.1**, Kotlin **2.2.10**, and Gradle wrapper **9.6.1** with JDK 17+. Use the single `com.pingidentity.sdks:*:2.3.0` skill version baseline; do not add direct Signals, commons-codec, or Bouncy Castle dependencies to every generated app.

## Released limitations

- **Journey RAR:** module-level `authorizationDetails` is available; per-Journey-run RAR is not exposed. See [Journey RAR limitation](oidc-rar.md#journey-limitation-in-230).
- **DaVinci conditional passkeys:** retain modal `FidoAuthenticationCollector.authenticate()`; no public pending/conditional collector API exists. See [DaVinci limitation](fido-conditional-ui.md#android-15-fido-conditional-ui).

These describe 2.3.0 availability only; they are not roadmap promises. DaVinci regex-validation work present after the tag is not part of this release guide.
