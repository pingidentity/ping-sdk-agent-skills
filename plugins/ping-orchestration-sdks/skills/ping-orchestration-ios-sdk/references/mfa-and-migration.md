# Migration, PingOne MFA, OATH, Push, and external providers

These products are task-specific additions, not extra wizard flow types. Link only the products the app uses. A valid tenant, provisioned devices, push entitlements and live provider configuration are separate prerequisites; compiling an example does not validate those integrations.

## Legacy authenticator migration

`PingAuthMigration` moves legacy **FRAuthenticator** OATH and Push credentials into the modern `PingOath` and `PingPush` storage. It does not migrate `FRAuth`/`FRSession` login sessions or tokens. `BindingMigration` is a separate API. Do not tell users that authenticating a migrated account is enough to preserve their existing login session.

Use `AuthMigration.start` when the app needs per-step updates. The returned `AsyncStream` must be consumed or the migration does not execute. `MigrationProgress` and `MigrationStep` come from `PingCommons`, not `PingAuthMigration`.

```swift
import PingAuthMigration
import PingCommons

func migrateAuthenticatorCredentials() async {
    let stream = AuthMigration.start { config in
        // Keep rollback information until migration has been validated.
        config.cleanupLegacyData = false
    }

    for await progress in stream {
        switch progress {
        case .started:
            break
        case .inProgress(let step, let current, let total):
            updateProgress(step: step, current: current, total: total)
        case .stepCompleted:
            break
        case .success:
            migrateDidSucceed()
        case .error(let step, let underlyingError):
            migrationDidFail(step: step, error: underlyingError)
        }
    }
}
```

A stream ending in `.error` with `AuthMigrationError.noLegacyDataFound` means no legacy authenticator data was found, not that login migration failed. The `AuthMigration.migrateIfNeeded` convenience consumes the stream and returns **only a Bool**: it is `true` if migration happened and `false` when no legacy data was found. It does not expose progress details or session-migration status.

A second run in the same process is a no-op and finishes without emitting more progress. With `cleanupLegacyData = false`, legacy information is deliberately retained for rollback; before explicitly deleting it, verify that the imported OATH and Push credentials work. `AuthMigration.isMigrationNeeded(accessGroup:)` is the read-only existence check.

For login/Journey migration instructions, use the ForgeRock-to-Ping Journey migration skill rather than adding these cases to that migration. That guide must not claim `AuthMigration` moves `FRAuth` or `FRSession` data.

## PingOne MFA

Link `PingOneMFA` and its public `pingone-mobile-sdk-ios` / `PingOneSDK` dependency. Runtime SDK initialization is not supplied by linking the package. `PingOneMFA.initialize` is idempotent and should be called first by **documented convention**, not because the glue code enforces a fictional `isInitialized` check:

```swift
import PingOneMFA

try await PingOneMFA.initialize(geo: .northAmerica)
try await PingOneMFA.pair(pairingKey: pairingKey)
```

Choose the actual geographic region: `.northAmerica`, `.europe`, `.australia`, `.canada`, or `.singapore`.

### APNs and notifications

Pass the **raw `Data` device token** from the APNs registration delegate to `setDeviceToken`. Debug builds use the sandbox token type; production builds use the production type.

```swift
func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
) {
    Task {
        try await PingOneMFA.setDeviceToken(deviceToken)
    }
}
```

Register the SDK categories on launch if the app handles actionable banner notifications. `getNotificationCategories()` is synchronous. In the app delegate, forward PingOne MFA payloads to `processRemoteNotification(userInfo:)`. For an action response, forward the action identifier, optional authentication method, and raw payload to `processRemoteNotificationAction(identifier:authenticationMethod:userInfo:)`. Keep any unsupported or other-vendor notification on the app's separate notification path.

```swift
@MainActor
func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
) {
    // Use a local, read-only snapshot across the non-Sendable APNs boundary,
    // matching the SDK sample; do not mutate its nested data while tasks run.
    nonisolated(unsafe) let userInfoCopy = userInfo
    Task {
        do {
            if let notification = try await PingOneMFA.processRemoteNotification(userInfo: userInfoCopy) {
                await MainActor.run { showMFA(notification) }
            }
            completionHandler(.newData)
        } catch {
            completionHandler(.failed)
        }
    }
}
```

The `nonisolated(unsafe)` snapshot is valid only under that read-only guarantee; it is not a general escape hatch for sharing mutable provider data between tasks.

`MFAPushNotification` can be nil when the SDK handles a test push or action internally. Branch on `pushType` (`.dry`, `.default`, `.challenge`), and use `getNumbersChallenge` for number matching. An optional `authenticationMethod` does not mean every request needs a separate biometric step; follow the requested interaction type.

`MFAPushNotification` and `PingPush.PushNotification` are different types. The SDK explicitly exposes `MFAPushNotification` for the MFA wrapper; use it and/or custom typealiases instead of relying on an ambiguous `PushNotification` short name:

```swift
let mfaNotification: MFAPushNotification
let amNotification: PingPush.PushNotification
```

### Accounts, partial errors, and OTP refresh

`getDeviceInfo()` returns both available accounts and optional non-fatal diagnostic errors. Some accounts may be usable even when the diagnostics are nonempty. No data plus an error is thrown; do not turn that into an empty successful account list.

```swift
let info = try await PingOneMFA.getDeviceInfo()
showAccounts(info.accounts)
if let diagnostics = info.errors, !diagnostics.isEmpty {
    showDiagnostics(diagnostics)
}

let otp = try await PingOneMFA.getOneTimePasscode()
showCode(otp.code, secondsRemaining: otp.secondsRemaining)
```

`getOneTimePasscode()` does not mean recover a previously emitted code forever. Ask for a new `OtpCodeInfo` when displaying or refreshing the current code; `secondsRemaining` is computed from the server validity timestamp and clamped to zero once expired. Pairing or OTP behavior requires a provisioned device and a working upstream service.

### DaVinci mobile-payload metadata

For a DaVinci `MetadataCollector`, confirm this step is actually the PingOne MFA mobile-payload request (`metadata["sdk"] == "MFA"` and `metadata["action"] == "MOBILE_PAYLOAD"`). Other metadata requests, including Protect and result-validation steps, have their own payload contracts.

After `PingOneMFA.initialize` by the convention above, call `generateMobilePayload()`, then call **`collector.setResult(["mobilePayload": payload])`** before advancing. On failure use `collector.setError(code:message:)` with the app's agreed error code and advance only through an explicit user choice; do not pretend an absent payload was collected.
```swift
import PingDavinci
import PingOneMFA

func resolveMobilePayload(for collector: MetadataCollector) async throws {
    let payload = try await PingOneMFA.generateMobilePayload()
    collector.setResult(["mobilePayload": payload])
}
```

`close()` is engine-managed — the app must not close the collector before its result is submitted.

## OATH: offline enrollment and codes

OATH credential enrollment is local: `OathClient.createClient` creates the client with storage/policy configuration, and `addCredentialFromUri` parses and stores a URI without needing an authentication server. A valid storage policy and a future QR-camera permission are integration concerns, not a network session requirement.

```swift
import PingOath

let client = try await OathClient.createClient()
let credential = try await client.addCredentialFromUri(uri)
let currentCode = try await client.generateCode(credential.id)
try await client.close()
```

For TOTP, `generateCode` produces the code for the current time period. HOTP advances its counter when generating a code. Keep credentials in the configured storage — don't write the `otpauth:` URI or secret into logs, regular app preferences, or a generated report.

`OathClient.close()` is **`async throws`**, so use `try await`. Keep the client alive while using it and close it deliberately in teardown or `defer`-equivalent error paths. A client factory is not a substitute for a session-management policy.

## Push: enrollment, approval, and expiry

`PushClient.createClient` constructs a fully initialized client with `PushConfiguration` (Keychain storage by default). `addCredentialFromUri` may perform server registration; unlike local OATH enrollment it is not generally an offline operation.

```swift
import PingPush

let client = try await PushClient.createClient()
let credential = try await client.addCredentialFromUri(uri)
if let notification = try await client.processNotification(userInfo: userInfo) {
    if notification.isExpired {
        // Do not let the user approve a notification whose TTL has elapsed.
        showExpired(notification.id)
    } else {
        let approved = try await client.approveNotification(notification.id)
    }
}
await client.close() // non-throwing; no `try`
```

`PushClient.setDeviceToken` takes a **String**, unlike the raw `Data` accepted by PingOne MFA. Do not pass one API's APNs token type into the other without the conversion required by that provider. Process the APNs `userInfo` payload with `processNotification(userInfo:)`.

`PushError.pushNumberChallengeError(String)` reports a rejected number-challenge response. `PushError.notificationExpired(notificationId:ttl:)` is a distinct case: include it in exhaustive switches and do not interpret it as a failure to connect. Present a fresh approval request only through the server's journey/authorization flow, never by retrying an expired approval automatically.

`PushNotification.isExpired` uses **`sentAt ?? createdAt`** plus `ttl`, evaluated on the device clock. Do not compute expiry exclusively from the moment the app happened to receive the notification, because that discards a server's existing send time. Anticipate clock skew and perform the same check before calling `approveNotification`, `denyNotification`, `approveChallengeNotification`, or `approveBiometricNotification`.

```swift
do {
    let approved = try await client.approveChallengeNotification(id, challengeResponse: answer)
} catch let PushError.pushNumberChallengeError(message) {
    showChallengeError(message)
} catch let PushError.notificationExpired(notificationId, ttl) {
    showExpiredNotification(id: notificationId, ttl: ttl)
} catch {
    showPushError(error)
}
```

## Native external identity providers

Use `PingExternalIdP` with the target-specific products. Their runtime prerequisites are not optional merely because the Journey or DaVinci collector has already been generated. These products are resolved dynamically by provider name, so the right product must actually be linked into the application.

| Product | Runtime prerequisites |
|---|---|
| `PingExternalIdPApple` | Native Sign in with Apple. Add the **Sign in with Apple** capability in the application target and configure the corresponding server-side Apple identity provider. |
| `PingExternalIdPGoogle` | A Google Cloud **iOS OAuth client** and the appropriate server OAuth client. Provide `GIDClientID`, `GIDServerClientID`, and a URL type using the reversed Google client ID, then deliver redirects to the Google request handler. |
| `PingExternalIdPFacebook` | A configured Facebook application with Facebook Login and the app bundle ID. Supply `FacebookAppID`, `FacebookClientToken`, the `fb<app-id>` URL type, requested scopes (commonly `email` and `public_profile`), and forward redirects to the Facebook request handler. |

For Full Journey and DaVinci generated apps, forward each incoming URL to `GoogleRequestHandler.handleOpenURL`, then to `FacebookRequestHandler.handleOpenURL` if Google did not handle it, and finally to `OpenURLMonitor.shared.handleOpenURL`. The app entry template retains that order plus the required product imports only when Full native social support is selected. Apply the provider placeholders and Apple capability rules in [assets/project-scaffolding.md](../assets/project-scaffolding.md); do not substitute OIDC-Web-only processing or invent provider configuration.

Journey's provider matching supports both ordinary Facebook and **Limited Login**. A provider containing `fb-limited` selects the Facebook handler with `FacebookLimitedLoginConfigurable.facebookLimitedLoginEnabled = true`; the ordinary `facebook` route sets it false. This setting is selected by the callback, not by an invented `FacebookLoginType` on `IdpCollector`. If the app uses a custom handler through the Journey `authorize(idpHandler:)` seam, explicit Limited Login configuration remains that handler's responsibility.

If Limited Login is selected but the app links only a plain `facebook` setup, review the privacy/tracking and authorization choices in the Facebook developer docs. This guide does not assume either tracking mode or App Tracking Transparency behavior; those are application and provider-policy requirements.
