# Advanced OIDC — SDK 2.3.0

This reference covers the RFC 8628 device grant, PAR, RAR, unified JSON configuration, and authorization-callback errors. Browser selection and redirect project settings are in [oidc-web-reference.md](oidc-web-reference.md).

## Device Authorization Grant

Create an `OidcDeviceClient` directly from `OidcClientConfig`, or use `createOidcDeviceClient(json:)` for unified JSON. The discovered OpenID document must contain `deviceAuthorizationEndpoint`.

`deviceAuthorization()` first initializes the client and requests a device code, then returns an `AsyncThrowingStream<DeviceFlowStatus, Error>`. Display the codes from `.started`; do not display or log `deviceCode`.

```swift
import Foundation
import Observation
import PingOidc

@Observable
@MainActor
final class DeviceFlowController {
    var userCode = ""
    var verificationUri = ""
    var pollingMessage = ""
    var errorMessage: String?
    var user: (any User)?

    private var pollingTask: Task<Void, Never>?
    private var browserTask: Task<Void, Never>?

    func start(using client: OidcDeviceClient) {
        cancel()
        pollingTask = Task {
            do {
                let stream = try await client.deviceAuthorization()
                for try await status in stream {
                    switch status {
                    case .started(let response):
                        userCode = response.userCode
                        verificationUri = response.verificationUri
                        if let verificationUriComplete = response.verificationUriComplete {
                            // A separate task leaves the polling loop running while the browser is open.
                            browserTask = Task {
                                do {
                                    try await client.authorize(
                                        verificationUriComplete: verificationUriComplete
                                    )
                                } catch is CancellationError {
                                    // Intentional controller cancellation is not a UI failure.
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        }
                    case .polling(let pollCount, let pollInterval, let nextPollAt):
                        pollingMessage = "Poll \(pollCount); next poll in \(pollInterval)s at \(nextPollAt)"
                    case .success(let authenticatedUser):
                        user = authenticatedUser
                    case .expired:
                        errorMessage = "The device code expired."
                    case .accessDenied:
                        errorMessage = "The user denied authorization."
                    case .failure(let error):
                        // The 2.3.0 implementation never yields this case; keep the switch exhaustive.
                        throw error
                    }
                }
            } catch is CancellationError {
                // Intentional controller cancellation is not a UI failure.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func cancel() {
        pollingTask?.cancel()
        browserTask?.cancel()
        pollingTask = nil
        browserTask = nil
    }
}
```

All six `DeviceFlowStatus` cases must be handled. In 2.3.0, `.success`, `.expired`, and `.accessDenied` are terminal values; initial request failures, decoding failures, and unrecognized terminal token-endpoint errors are thrown. Recoverable polling transport errors back off and produce another `.polling` value. The implementation never yields `.failure`, but the public enum includes it and an exhaustive app switch must handle it.

`authorize(verificationUriComplete:)` is UIKit-only and uses `SFSafariViewController`. Awaiting it does not pause the independent polling loop. Cancel the polling task to stop the flow; terminating stream iteration cancels its internal polling task. Cancel the separate browser task as well when the app abandons the flow.

## Pushed Authorization Requests (PAR)

Set `par` on `OidcClientConfig`, then use the **asynchronous** `generateAuthorizeUrl` overload:

```swift
let config = OidcClientConfig()
config.clientId = "client-id"
config.scopes = ["openid"]
config.redirectUri = "myapp://callback"
config.discoveryEndpoint = "https://example.com/am/oauth2/alpha/.well-known/openid-configuration"
config.par = true

let client = OidcClient(config: config)
let authorizeUrl = try await client.generateAuthorizeUrl()
```

The `generateAuthorizeUrl(customParams:authorizationDetails:) async throws -> URL` overload calls `oidcInitialize()` before choosing the request path. When `par` is true and the initialized OpenID document contains `pushedAuthorizationRequestEndpoint`, the SDK POSTs the authorization parameters and returns an authorize URL containing `request_uri` and `client_id`. Otherwise, it uses the standard query-parameter flow.

The synchronous `generateAuthorizeUrl(customParams:authorizationDetails:)` **never performs PAR**, even when `config.par` is true, and does not initialize discovery. It throws `OidcError.networkError(message: "HTTP client not found")` when `config.httpClient` is missing, regardless of the PAR setting. Call `try await config.oidcInitialize()` before synchronous use when the SDK is expected to initialize the configuration.

## Rich Authorization Requests (RAR)

Use typed `AuthorizationDetail` values for RFC 9396. `additionalFields` uses `AuthorizationDetailValue`; JSON numbers are `.double`, not `.int`.

```swift
let paymentDetails = AuthorizationDetail(
    type: "payment_initiation",
    locations: ["https://api.example.com/payments"],
    actions: ["create"],
    additionalFields: [
        "instructedAmount": .object([
            "currency": .string("USD"),
            "amount": .double(42.50)
        ]),
        "recurring": .bool(false)
    ]
)

config.authorizationDetails = [paymentDetails]

// A per-call value overrides the configuration and reaches a PAR POST body.
let authorizeUrl = try await client.generateAuthorizeUrl(
    authorizationDetails: [paymentDetails]
)
```

For a web workflow's per-login option, assign `OidcOptions.authorizationDetails` inside `authorize(configure:)`. Do not use a raw `additionalParameters["authorization_details"]` value when a typed value covers the same request.

The single `authorization_details` parameter has this precedence:

1. Per-call typed `authorizationDetails`, or the reserved per-call raw value when no typed value is present.
2. `OidcClientConfig.authorizationDetails`.
3. Raw `OidcClientConfig.additionalParameters["authorization_details"]`.

A response token can carry the authorization details actually granted by the server in `Token.authorizationDetails`; these are not copied from the request. If the app retains both an ordinary token and a RAR token, use separate clients and separate storage accounts, for example `KeychainStorage<Token>(account: "APP_OIDC_TOKEN")` and `KeychainStorage<Token>(account: "APP_OIDC_RAR_TOKEN")`. Keychain items are keyed by account, so sharing an account overwrites one token with the other.

`AuthorizationDetail.wireValue(_:)` serializes the typed array to the JSON-array string used on the wire and can throw. `OidcClientConfig.buildAuthorizeParams(pkce:extraParameters:onParam:)` is also `throws` at 2.3.0; it belongs to the configuration, not to `OidcClient`:

```swift
let pkce = Pkce.generate()
var parameters: [String: String] = [:]
try config.buildAuthorizeParams(pkce: pkce) { name, value in
    parameters[name] = value
}
```

## Unified JSON and discovery-free configuration

`OidcWebClient.createOidcWebClient(json:)` returns `Result<OidcWebClient, Error>`. `OidcDeviceClient.createOidcDeviceClient(json:)` follows the same parsing model. Keys are camelCase, including `authorizationDetails`; RAR objects in JSON are converted to typed details and malformed values fail parsing.

The top-level `timeout` is milliseconds. If omitted, the JSON factory uses **15 seconds**, unlike the 30-second default in `createOidcWebClient(block:)`.

```swift
let json: [String: Any] = [
    "oidc": [
        "clientId": "client-id",
        "redirectUri": "myapp://callback",
        "scopes": ["openid", "profile"],
        "par": true,
        "authorizationDetails": [[
            "type": "account_information",
            "actions": ["read"]
        ]],
        "openId": [
            "authorizationEndpoint": "https://example.com/authorize",
            "tokenEndpoint": "https://example.com/token",
            "pushedAuthorizationRequestEndpoint": "https://example.com/par",
            "userinfoEndpoint": "https://example.com/userinfo"
        ]
    ]
]

switch OidcWebClient.createOidcWebClient(json: json) {
case .success(let client):
    break // Use the configured client.
case .failure(let error):
    break // Handle JsonConfigError or a configuration validation error.
}
```

Omitting `discoveryEndpoint` is valid only with an `openId` object containing a non-blank `tokenEndpoint`; no discovery request is then made. Supply every other endpoint required by the operations the app performs—for example, `authorizationEndpoint` for browser authorization and `deviceAuthorizationEndpoint` for the device grant. With both `discoveryEndpoint` and `openId`, discovery runs and `openId` supplies endpoint overrides. A missing discovery/openId source or a missing no-discovery token endpoint fails before any tenant request.

## OAuth callback errors and state

`OAuthAuthorizationError` is a struct with `code`, optional `description`, and optional `errorUri`. It is not an `OidcError` enum case. `OidcClient.extractCodeAndGetToken(from:)` wraps it as the **cause** of `.authorizeError` when the authorization server returns an error instead of a code:

```swift
do {
    _ = try await client.extractCodeAndGetToken(from: callbackURL)
} catch let oidcError as OidcError {
    switch oidcError {
    case .authorizeError(let cause, let message):
        if let authorizationError = cause as? OAuthAuthorizationError {
            let serverCode = authorizationError.code
            let serverDescription = authorizationError.description
            let documentationUrl = authorizationError.errorUri
        }
    default:
        let message = oidcError.localizedDescription
    }
} catch {
    // Other thrown errors.
}
```

`OidcClient.extractOAuthError(from:)` publicly parses an OAuth error from query or fragment parameters. This helper only parses fields; it does not validate state or complete authorization.

During token extraction, when an expected state is available, a missing or mismatched callback `state` throws `.authorizeError`. This rejection happens **before** an OAuth server error is surfaced, so an error redirect with invalid state is not trusted. State checking is skipped only when no expected state was recorded; do not use that as a reason to bypass normal SDK state generation and validation.

Authorization codes are read from the **query only**. A fragment-delivered `#code=...` is not extracted and results in `.authorizeError(message: "Authorization code not found")` after any state/error checks. Fragment-delivered OAuth error fields, by contrast, are supported by `extractOAuthError(from:)` and the normal error-result path.
