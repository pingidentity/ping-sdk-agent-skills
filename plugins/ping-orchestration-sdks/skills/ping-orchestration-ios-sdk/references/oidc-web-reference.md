# OIDC Web Flow — SDK 2.3.0 Reference

Use `OidcWebClient` when the identity provider hosts the login page. For device authorization, PAR, RAR, JSON configuration, and callback-error details, read [oidc-advanced.md](oidc-advanced.md).

## Configuration ownership

`OidcWebClient` is a `typealias OidcWebClient = Workflow`, not a separate workflow subclass. The browser login facade is UIKit-only. The block factory supplies an `OidcWebClientConfig`, which is a `WorkflowConfig` subclass:

```swift
let client = OidcWebClient.createOidcWebClient { webConfig in
    webConfig.browserType = .authSession
    webConfig.browserMode = .login
    webConfig.module(PingOidc.OidcModule.config) { oidcConfig in
        oidcConfig.clientId = "client-id"
        oidcConfig.scopes = ["openid", "profile"]
        oidcConfig.redirectUri = "myapp://callback"
        oidcConfig.discoveryEndpoint = "https://example.com/am/oauth2/alpha/.well-known/openid-configuration"
    }
}
```

Do not set OIDC fields directly on `webConfig`; set them on its `OidcClientConfig` module.

### `OidcWebClientConfig` / inherited `WorkflowConfig` properties

| Property | Type | Default | Notes |
|---|---|---|---|
| `browserType` | `BrowserType` | `.authSession` | Selects the external user agent. |
| `browserMode` | `BrowserMode` | `.login` | `.login`, `.logout`, or present-only `.custom`. |
| `timeout` | `TimeInterval` | `30` seconds | The block factory overrides the base 15-second default with 30. |
| `logger` | `Logger` | `LogManager.logger` | Use `LogManager.standard` for console logging. |
| `httpClient` | `HttpClientProtocol!` | `nil` | Workflow registration creates the default client when unset. |

### `OidcClientConfig` properties through `module(OidcModule.config)`

| Property | Type | Notes |
|---|---|---|
| `clientId` | `String` | Required. |
| `scopes` | `Set<String>` | Include `openid` for OIDC. |
| `redirectUri` | `String` | Absolute custom-scheme or HTTPS URI; configure it to match the browser choice. |
| `discoveryEndpoint` | `String` | Discovery document URL. Alternatively provide `openId` directly when using lower-level APIs or unified JSON. |
| `openId` | `OpenIdConfiguration?` | Explicit OpenID endpoints; supplying this document skips discovery during initialization. |
| `acrValues`, `loginHint`, `state`, `nonce` | `String?` | Optional authorization parameters. |
| `display`, `prompt`, `uiLocales` | `String?` | Optional authorization parameters. |
| `storage` | `StorageDelegate<Token>` | Defaults to the `ACCESS_TOKEN_STORAGE` Keychain account. Give distinct clients distinct accounts. |
| `refreshThreshold` | `Int64` | Seconds before expiry to refresh; `0` disables threshold-based refresh. |
| `additionalParameters` | `[String: String]` | Static extra parameters; per-login values belong in `OidcOptions`. |
| `par` | `Bool` | Enables PAR on the asynchronous authorization URL path. |
| `authorizationDetails` | `[AuthorizationDetail]?` | Typed RFC 9396 details for every authorization request from this configuration. |
| `logger`, `httpClient` | `Logger`, `(any HttpClientProtocol)?` | Lower-level OIDC client settings; ordinary web workflows normally use the enclosing workflow setup. |

PKCE is generated internally and has no public on/off toggle. See [oidc-advanced.md](oidc-advanced.md) before enabling `par` or `authorizationDetails` directly.

## Redirects and browser selection

Register the exact redirect URI with the authorization server. Client project setup then depends on both its scheme and `browserType`:

| `BrowserType` | Custom-scheme redirect | HTTPS Universal Link redirect |
|---|---|---|
| `.authSession` | Register the custom URL scheme through generated Info settings. `ASWebAuthenticationSession` receives the callback; do not add `OpenURLMonitor`. | Add `webcredentials:<host>` to associated domains and configure the host's association file. Requires iOS 17.4+ / macOS 14.4+ for `ASWebAuthenticationSession.Callback.https`; no `OpenURLMonitor`. |
| `.ephemeralAuthSession` | Same as `.authSession`, using an ephemeral browser session. | Same as `.authSession`, using an ephemeral browser session. |
| `.sfViewController` | Register the custom URL scheme and forward `.onOpenURL` to `OpenURLMonitor`. | Add `applinks:<host>` and forward the Universal Link through `.onOpenURL` to `OpenURLMonitor`. |
| `.nativeBrowserApp` | Same URL-scheme and `OpenURLMonitor` setup as `.sfViewController`; also handle foreground activation. | Same `applinks` and `OpenURLMonitor` setup as `.sfViewController`; also handle foreground activation. |

For Safari view-controller and native-browser modes, `OpenURLMonitor` matches the callback **scheme only**, not its host or path. OAuth state validation remains necessary. HTTPS redirects used with those modes still depend on correct Universal Link association and delivery by iOS.

`BrowserMode.custom` is present-only: after successful presentation, the launcher returns the launch URL without waiting for a redirect. It is not an OIDC login-completion mode.

Two HTTPS-specific failures can appear as the cause of `OidcError.authorizeError`:

- `BrowserError.httpsCallbackUnsupportedOS`: an auth-session HTTPS callback was requested below iOS 17.4 / macOS 14.4.
- `BrowserError.invalidHTTPSRedirectConfiguration`: an HTTPS redirect has no usable host from which to construct the OS callback.

The generated-project settings and conditional app-entry markers are documented in [project-scaffolding.md](../assets/project-scaffolding.md).

## `authorize()` and its two error channels

`authorize()` is `async throws` and returns `Result<User, OidcError>`. Handle thrown initialization/transport failures and the returned authorization result separately:

```swift
do {
    let result = try await AppOidc.shared.oidcWebClient.authorize { options in
        options.additionalParameters = ["custom_param": "value"]
    }
    switch result {
    case .success(let user):
        break // Navigate with the authenticated user.
    case .failure(let oidcError):
        break // Display oidcError.localizedDescription.
    }
} catch {
    print(error.localizedDescription)
}
```

### All five `OidcError` cases

- `.authorizeError(cause:message:)`
- `.networkError(cause:message:)`
- `.apiError(code:message:)`
- `.configurationError(message:)`
- `.unknown(cause:message:)`

`OAuthAuthorizationError` is a separate struct, not a sixth `OidcError` case. For server-provided `error`, `error_description`, and `error_uri`, inspect an `.authorizeError` cause as shown in [oidc-advanced.md](oidc-advanced.md).

## User, token, and sign-out lifecycle

```swift
let user: User? = await AppOidc.shared.oidcWebClient.user()
// oidcLoginUser() is an alias for user().

if let user {
    let tokenResult: Result<Token, OidcError> = await user.token()
    let userInfoResult: Result<UserInfo, OidcError> = await user.userinfo(cache: false)
    await user.revoke()
}
_ = await AppOidc.shared.oidcWebClient.signOff()
```

Revocation and `signOff()` are separate operations. Revoke the user's token when required, then sign off to clear the client session and run the configured sign-out flow.

## Generated ViewModel error presentation

The generated `OidcLoginViewModel` preserves the typed `Result` and exposes the OAuth server fields without confusing them with enum cases:

```swift
func errorMessage(for oidcError: OidcError) -> String {
    if case .authorizeError(let cause, _) = oidcError,
       let authorizationError = cause as? OAuthAuthorizationError {
        return authorizationError.localizedDescription
    }
    return oidcError.localizedDescription
}
```

## Multi-flow `ConfigurationManager` factory

```swift
private static func buildOidcWebClient(_ config: Configuration) -> OidcWebClient {
    OidcWebClient.createOidcWebClient { webConfig in
        webConfig.browserType = .authSession
        webConfig.browserMode = .login
        webConfig.logger = LogManager.standard
        webConfig.module(PingOidc.OidcModule.config) { oidcConfig in
            oidcConfig.clientId = config.clientId
            oidcConfig.scopes = Set<String>(config.scopes)
            oidcConfig.redirectUri = config.redirectUri
            oidcConfig.discoveryEndpoint = config.discoveryEndpoint
            oidcConfig.storage = KeychainStorage<Token>(account: "ACCESS_TOKEN_STORAGE_OIDCWEB")
            // Set acrValues only when the selected configuration provides it.
        }
    }
}
```
