# Device management, identifiers, tampering, and device profile

Use these products only for an integration that needs them; no additional wizard flow type is attached.

## Device Client

`DeviceClient` manages devices through PingAM/AIC. `DeviceClientConfig` is a **struct** containing the server URL, realm, session cookie name, the current SSO token, and an HTTP client. Supply a valid session token, not a Journey name or an OIDC client ID.

```swift
import PingDeviceClient

let config = DeviceClientConfig(
    serverUrl: "https://example.com/am",
    realm: "alpha",
    cookieName: "iPlanetDirectoryPro",
    ssoToken: ssoToken
)
let deviceClient = DeviceClient(config: config)
```

The caller owns token validation and refresh; `DeviceClient` does not refresh the SSO token. Obtain a new valid token through the app’s session-auth path and construct/update the configured client appropriately. Do not log the token.

**Hold the client strongly.** Its five repository properties are `lazy`, while repository implementations retain an unowned reference to the client. Accessing a repository out of an autoreleased client is an ownership bug, even if it compiles:

```swift
// Keep this value alive for as long as the repositories are used.
let deviceClient = DeviceClient(config: config)
```

The repositories are:

| Property | Device kind | Operations |
|---|---|---|
| `oath` | TOTP/HOTP authenticator devices | get, update, delete |
| `push` | Push authenticator devices | get, update, delete |
| `bound` | Device-binding records | get, update, delete |
| `profile` | Device profiling records | get, update, delete |
| `webAuthn` | WebAuthn/FIDO credentials | get, update, delete |

For example:

```swift
let result = await deviceClient.oath.get()
switch result {
case .success(var devices):
    if !devices.isEmpty {
        devices[0].deviceName = "Work Phone"
        let updateResult = await deviceClient.oath.update(devices[0])
        if case .failure(let error) = updateResult {
            showDeviceError(error)
        }
    }
case .failure(let error):
    showDeviceError(error)
}
```

Each operation returns a `Result`. Do not name a device update as successful until it succeeds, and do not delete a device or revoke a credential just because the client constructed successfully. Name or certification changes belong to the application flow with explicit user authorization.

## Device identifiers

`DefaultDeviceIdentifier` is an actor whose throwing async `id` returns a cached identifier or creates/persists one. Construction itself may also throw when storage encryption cannot initialize.

```swift
import PingDeviceId

let identifier = try DefaultDeviceIdentifier()
let deviceId = try await identifier.id
```

`DeviceIdentifierConfiguration` allows a custom key size, Keychain account, encryption choice, and `legacyKeychainAccessGroup` when migrating an identifier from the legacy SDK with a non-default access group. Use `DeviceIdentifierConfiguration.default` fields and change only settings actually needed by the application. `UUIDDeviceIdentifier` is the fallback actor used when key-pair generation fails; it persists a UUID and derives the identifier from its bytes. It still uses Keychain storage rather than creating a fresh random ID on every access.

```swift
import PingDeviceId
import PingLogger

let configuration = DeviceIdentifierConfiguration(
    keySize: DeviceIdentifierConfiguration.default.keySize,
    keychainAccount: DeviceIdentifierConfiguration.default.keychainAccount,
    useEncryption: DeviceIdentifierConfiguration.default.useEncryption,
    legacyKeychainAccessGroup: "com.example.shared"
)
let identifier = try DefaultDeviceIdentifier(
    configuration: configuration,
    logger: LogManager.standard
)
let deviceId = try await identifier.id
```

Different account/access-group configuration changes which durable identifier the app can find. Test both migration and a fresh install; maintaining the identifier across application restarts is not the same as generating a new UUID per process.

## Tamper detection

`TamperDetector` is a `@MainActor` class. Call **`TamperDetector.analyze(forceRunOnSimulator:)` on an instance**, not as `TamperDetector.analyze()` static API.

```swift
import PingTamperDetector

@MainActor
func assessDeviceIntegrity() -> Double {
    let detector = TamperDetector()
    return detector.analyze(forceRunOnSimulator: false)
}
```

The score is a device-tampering signal from 0.0 to 1.0, using the greatest value from the configured detectors. It is not proof of a jailbreak and should not silently become a blanket rejection without application/server policy and error handling. A simulator normally returns 0.0 unless `forceRunOnSimulator` is true; use that escape hatch only in appropriate tests. With the default false setting, reporting 0.0 on Simulator is not evidence about a physical device. An empty detector collection returns 1.0.

Compose `TamperDetector(customDetectors:)` or the initializer with an explicit detector array when adding application-owned detectors that conform to `TamperDetectorProtocol`.

## Device Profile permissions and metadata

Link `PingDeviceProfile` explicitly and inspect `DeviceProfileCallback.collect(configBlock:)` results — a failed collection does not write client-error output. See [FIDO and device approval](fido-advanced.md) for the callback and `PlatformCollector(includeModelName:)` behavior.

Metadata collection is controlled by the callback’s `metadata` setting plus the supplied `DeviceProfileConfig`. Custom `collectors` replace the default collector list when that is intentional; do not add unrelated collectors just to sample every capability.

Location requires an explicit consent flow, and the Info keys present decide which prompt the SDK shows. When permission is undetermined, `LocationManager` calls `requestAlwaysAuthorization()` if `NSLocationAlwaysAndWhenInUseUsageDescription` exists, and falls back to When In Use authorization only when that key is absent and `NSLocationWhenInUseUsageDescription` exists. With neither key, collection fails. Supply a meaningful `NSLocationWhenInUseUsageDescription` in the target’s generated Info build settings and add the Always key only when the application genuinely needs always authorization: adding it turns the device-profile prompt into an Always request. Do not tell users a location was collected when permission was denied or unavailable.

```swift
import PingDeviceProfile

let configBlock: (DeviceProfileConfig) -> Void = { config in
    config.metadata = true
    config.location = false // Do not opt into location just for a metadata-only journey.
}
```

When a journey actually requires location, enable `config.location`, include `NSLocationWhenInUseUsageDescription`, and wait for `collect(configBlock:)`. Consent and background foreground timing remain app-level responsibilities.
