# Rich Authorization Requests (RFC 9396)

Android SDK 2.3.0 supports RFC 9396 authorization details in OIDC authorization requests. RAR describes granular authorization; it is **not an OAuth scope**. Authorization-detail `type` values and their type-specific fields are defined by the authorization server or its API profile, not predefined by the SDK.

## AuthorizationDetail model

```kotlin
AuthorizationDetail(
    type = "account_information", // Example only: use a type your server defines.
    locations = listOf("https://api.example.com/accounts"),
    actions = listOf("list_accounts"),
    datatypes = listOf("accounts"),
    privileges = listOf("read"),
    additionalFields = mapOf(
        "serverDefinedMember" to JsonPrimitive("server-defined-value"),
    ),
)
```

| Property | Type | Meaning |
|---|---|---|
| `type` | `String` | Required authorization-detail type identifier |
| `locations` | `List<String>?` | Resource servers to which authorization applies |
| `actions` | `List<String>?` | Requested actions at the resource |
| `datatypes` | `List<String>?` | Requested kinds of data |
| `privileges` | `List<String>?` | Requested types or levels of privilege |
| `additionalFields` | `Map<String, JsonElement>` | Arbitrary type-specific JSON members, keyed by wire name |

Unknown members are captured in `additionalFields` when decoding and merged back during serialization. An extension key that collides with `type`, `locations`, `actions`, `datatypes`, or `privileges` is not emitted as a duplicate; the typed property wins. Absent optional members are omitted from the authorization request rather than serialized as JSON `null`.

## Configure module-level details

Use module-level details when the same request applies to each authorization performed by that OIDC configuration:

```kotlin
import com.pingidentity.oidc.AuthorizationDetail
import com.pingidentity.oidc.OidcWebClient
import com.pingidentity.oidc.module.Oidc

val webClient = OidcWebClient {
    module(Oidc) {
        clientId = "<oauth_client_id>"
        discoveryEndpoint = "<discovery_endpoint>"
        redirectUri = "<redirect_uri>"
        scopes = mutableSetOf("openid", "profile")
        authorizationDetails = listOf(
            AuthorizationDetail(
                type = "<server_defined_type>",
                actions = listOf("<server_defined_action>"),
            ),
        )
    }
}
```

## Override details for one OidcWebClient call

`OidcWebClient.authorize` accepts a `Parameters.() -> Unit` block. Its `authorizationDetails` function has both list and vararg overloads:

```kotlin
// List overload
webClient.authorize {
    authorizationDetails(
        listOf(
            AuthorizationDetail(type = "<server_defined_type>"),
        ),
    )
}

// Vararg overload
webClient.authorize {
    authorizationDetails(
        AuthorizationDetail(type = "<first_server_defined_type>"),
        AuthorizationDetail(type = "<second_server_defined_type>"),
    )
}
```

A non-empty per-call list replaces the configured list for that request. An empty list is a no-op, so a configured or additional-parameter value still applies.

### Parameter precedence

The request emits `authorization_details` exactly once. Highest to lowest precedence:

1. **Per-call value** — supplied by `authorize { authorizationDetails(...) }` or a raw `"authorization_details" to <serialized_json>` mapping.
2. **Hand-serialized additional parameter** — `additionalParameters["authorization_details"]`.
3. **Configured typed list** — `OidcClientConfig.authorizationDetails`.

Within one `authorize` block, the typed function and raw mapping share the same parameter key, so the last write wins. Prefer the typed API over hand serialization. These precedence rules replace values by parameter key; they do not merge lists.

## PAR behavior

Set `par = true` only when discovery exposes a supported Pushed Authorization Request endpoint. With PAR disabled, `authorization_details` is sent with the other authorization parameters on the authorization URL. With PAR enabled, it is serialized into the PAR form body; the browser authorization request then carries the returned `request_uri` and `client_id`. The SDK does not require RAR to use PAR, or PAR to use RAR.

## JSON configuration

For `OidcWebClient(json)`, place the camel-case **`authorizationDetails`** key inside the `oidc` object. Its value is an array of detail objects; extension members sit directly on each object:

```json
{
  "oidc": {
    "clientId": "<oauth_client_id>",
    "discoveryEndpoint": "<discovery_endpoint>",
    "redirectUri": "<redirect_uri>",
    "scopes": ["openid", "profile"],
    "par": true,
    "authorizationDetails": [
      {
        "type": "<server_defined_type>",
        "actions": ["<server_defined_action>"],
        "locations": ["<resource_server_url>"],
        "datatypes": ["<server_defined_datatype>"],
        "privileges": ["<server_defined_privilege>"],
        "serverDefinedMember": {
          "nested": "value"
        }
      }
    ]
  }
}
```

JSON configuration supplies module-level details. Use the Kotlin DSL for per-call typed details and for custom token storage isolation.

## Granted details on Token

After token exchange, inspect `token.authorizationDetails: List<AuthorizationDetail>?` for the authorization details granted and echoed by the server. Granted details can differ from requested details. Use this metadata for UI or client-side flow decisions; the resource server remains the enforcement authority. Do not log the details or token.

Decoding is deliberately lenient so malformed granted-details metadata does not reject an otherwise valid access token:

- A non-array `authorization_details` value becomes `null` and triggers an SDK warning.
- An invalid array entry is dropped with an SDK warning; other valid entries remain.
- If every array entry is invalid, the result is an empty list.
- No `authorization_details` value (or JSON `null`) produces `null`.

Handle both `null` and an empty list when displaying or checking granted authorization.

## Keep an existing login token alongside a RAR token

Each workflow keeps one token in its configured storage. Browser-based `OidcWebClient` authorization revokes and replaces the token currently in that workflow's storage before starting a new authorization. Consequently, starting RAR on the original client—or on another client using the same storage file—can revoke Token A and replace it with Token B.

Use a second `OidcWebClient` with a different encrypted DataStore file when both tokens must remain available:

```kotlin
storage {
    fileName = "com.example.myapp.rar.tokens"
}
```

The default file name is `com.pingidentity.sdk.v1.tokens`. Distinct `fileName` values create independent token slots; changing only Kotlin variable names does not. JSON-created clients cannot configure storage and therefore are not suitable for this dual-token setup.

- Disable repeated submission while an `authorize` call is in progress. Reauthorizing either browser client revokes/replaces that client's own token, not the other client's token when storage is distinct.
- Call `token()` on the appropriate client's `User`; pass the resulting access token only to the intended API and never log it.
- Revoke only the RAR token through the RAR client's `User.revoke()`, and revoke only the original token through the original client's `User.revoke()`.
- Full logout requires separate `logout()` calls on both users. Neither workflow knows about the other's storage. Attempt both independently even when one fails; the template's `logoutBothSessions()` retains both failures rather than skipping the second call.
- Storage separation does not isolate the browser cookie jar. A second authorization can reuse SSO in Custom Tabs without prompting for credentials.

The complete integration-shaped example, including independent token retrieval, revocation, and logout, is in [assets/OidcRar.kt.template](../assets/OidcRar.kt.template).

## Journey limitation in 2.3.0

Journey can use **module-level** `authorizationDetails` on `com.pingidentity.journey.module.Oidc`. The release does not expose authorization details scoped to an individual `journey.start(...)` run. Do not promise per-Journey-run RAR or copy the `OidcWebClient.authorize { ... }` parameter block into Journey code.
