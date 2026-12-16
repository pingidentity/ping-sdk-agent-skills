---
name: ping-orchestration-ios-sdk
description: >-
  Build iOS apps with the Ping Orchestration iOS SDK (formerly ForgeRock
  forgerock-ios-sdk; Swift Package: `Ping/ping-ios-sdk`) using Journey, DaVinci,
  or OIDC. Use for PingOne, AIC, or PingAM login; SwiftUI callback/collector
  rendering; FIDO/passkeys; Protect, ExternalIdP, device binding, OATH or Push
  MFA; KeychainStorage; OIDC centralized login and redirects; PingOne Recognize
  face biometrics; ForgeRock migration; Journey export analysis; troubleshooting;
  or automated Xcode project scaffolding and branding. Invoke proactively for
  "add PingOne login", "use ping-ios-sdk", "add passkeys or MFA", "add OIDC
  centralized login", "add Recognize", "migrate from ForgeRock", or "create a
  Ping iOS sample".
license: MIT
metadata:
  author: Ping Identity
  version: "1.1.0"
compatibility: "XcodeBuildMCP is needed for automated Xcode project scaffolding."
---

## Skill Parameters

For Journey inquiry and manipulation, use the AIC Remote MCP Server when available; otherwise, use local manifests and Journey exports.

This skill accepts an optional argument string when invoked as `/ping-orchestration-ios-sdk <args>`.

### No-arg Invocation — Wizard Mode

When invoked with **no arguments** (`/ping-orchestration-ios-sdk`), run the wizard:

**Step W1 — Determine intent** using `AskUserQuestion`:

```
"What would you like to do?"
Options:
  A) Build a new sample app      — scaffold a complete Xcode project with full Ping branding
  B) Integrate into existing app — generate only the SDK files to drop into your project
  C) Browse the reference guide  — show the full SDK reference
  D) Something else              — let me describe what I need
```

- **A / B** → Step W1b, then Step W1c, then Step W2
  - A: follow with Automated Project Creation (read [assets/project-scaffolding.md](assets/project-scaffolding.md))
  - B: generate SDK integration files only (no Xcode project scaffolding)
- **C** → display the reference guide from "Ping SDK for iOS — Integration Guide" onward. Stop.
- **D** → follow-up free-text question, then route accordingly.

**Step W1b — Determine flowType** using `AskUserQuestion` if it is not already known:

```
"Which integration would you like?"
Options:
  Journey — native callbacks rendered in your app
  DaVinci — native collectors rendered in your app
  OIDC Web — a hosted sign-in page in a browser
```

Do not ask for a Journey export before this selection is resolved: exports apply only to Journey.

**Step W1c — Manifest / Journey export check** (Journey flow only).

Run this check **only after `flowType` is known and is `journey`**. For DaVinci or OIDC Web, skip it and go directly to Step W2.

Silently check the working directory for `.ping/journey-manifest.*.json`:
- Exactly one match: load it. Pre-populate `journeyName`, `serverUrl`, `realm`, and `cookieName` (from `sessionCookieName`) plus `callbackTier` (from `recommendedCallbackTier`) without asking. Its `callbackUnion` resolves through [assets/sdk-capabilities.json](assets/sdk-capabilities.json). Skip the export offer and continue to Step W2.
- **Multiple manifest matches:** ask which file to use, naming their paths. Do not choose silently. **Do not merge** manifests. If the user selects none, offer the export question below as if no manifest exists.
- No match or no manifest selected: ask whether the user has a Journey export JSON file. Run Section 13 when supplied and pre-populate `journeyName`, `callbackTier`, and `serverUrl` from its output. Otherwise continue to Step W2.

**Step W2 — Collect configuration** (required for A and B).

Offer an explicit choice of **"Provide configuration"** or **"Use placeholders"**. Placeholder mode supplies reserved values for client ID, redirect URI, discovery endpoint, Journey server URL, realm, cookie name, and journey name. Does not fabricate an output directory. Option A still needs the real `outputPath`, and an unspecified `appName` can use `MyApp`. For manifest-driven generation, keep the manifest's exact callback set. Without that set, ask which tier the placeholder sample should use (default Basic).

Otherwise collect real values. **`AskUserQuestion` accepts at most four questions per call**, so split configuration into these batches instead of one oversized call. Skip fields already supplied by the manifest, export, invocation arguments, or the user:

1. App/bundle basics: `appName`, `outputPath` for option A, `clientId`, `redirectUri`.
2. Shared OIDC settings: `discoveryEndpoint`, `scopes`.
3. Journey server/tree settings (at most four fields in one call): `serverUrl`, `realm`, `cookieName`, `journeyName`.
4. Flow choices, each in its own `AskUserQuestion` call: Journey `callbackTier` in a separate `AskUserQuestion` call from the preceding server/tree batch; DaVinci `callbackTier` and `acrValues` in one two-field call; OIDC Web `browserType` and `acrValues` in one two-field call.

Defaults below remain applicable. Do not proceed until every real required field has a value or the user explicitly chose placeholders. Use the parameter table below to construct only the relevant questions; it is not a request to ask everything at once.

**Common parameters (all flows):**

| Parameter | Required | Default | Description |
|---|---|---|---|
| `appName` | Yes | — | App name used for Swift types, `PingHeaderView` title, and bundle ID. E.g. `PingDemo` |
| `outputPath` | Yes (option A only) | — | Directory to write the Xcode project (absolute path) |
| `flowType` | Yes | — | `oidc-web` · `journey` · `davinci` |
| `clientId` | Yes | — | OAuth 2.0 Client ID |
| `redirectUri` | Yes | — | OAuth 2.0 redirect URI: custom scheme (for example `myapp://callback`) or HTTPS Universal Link |
| `discoveryEndpoint` | Yes | — | Full OIDC discovery URL ending in `/.well-known/openid-configuration` |
| `scopes` | No | `openid profile email` | OAuth 2.0 scopes, space-separated |

**Journey-only additional parameters:**

| Parameter | Required | Default | Description |
|---|---|---|---|
| `serverUrl` | Yes | — | PingAM/AIC server base URL (no trailing `/`) |
| `realm` | No | `alpha` | Authentication realm |
| `cookieName` | No | `iPlanetDirectoryPro` | Session cookie name — **tenant-specific**; confirm from AIC Native Console → Access Management → `<realm>` → Authentication → Settings → Core → Cookie Name, or read from the Journey Node Manifest's `sessionCookieName` field |
| `journeyName` | No | `Login` | Journey tree name |
| `callbackTier` | Yes | — | `basic`, `standard`, or `full` (see Section 12) |

**DaVinci-only additional parameters:**

| Parameter | Required | Default | Description |
|---|---|---|---|
| `callbackTier` | Yes | — | `basic`, `standard`, or `full` (see Section 12) |
| `acrValues` | No | _(none)_ | Optional ACR values string — omit entirely if not provided |

**Full native social parameters (Journey or DaVinci with native IdP support):**

Collect these only when the Full native IdP capability is selected, in separate Google and Facebook `AskUserQuestion` calls. Each value is required for real native login; placeholder mode leaves explicitly nonfunctional provider placeholders for later replacement.

| Parameter | Required | Description |
|---|---|---|
| `googleClientId` / `googleServerClientId` | Full native Google | iOS OAuth client ID and corresponding server OAuth client ID |
| `googleReversedClientId` | Full native Google | Reversed client ID shown by the Google iOS OAuth client; never derive or invent it |
| `facebookAppId` / `facebookClientToken` | Full native Facebook | Facebook app ID and client token; URL scheme is exactly `fb<facebookAppId>` |

Add the **Sign in with Apple** capability when Full native Apple support is generated. DaVinci Full also requires a separate `pingOneRegion` choice: North America, Europe, Australia, Canada, or Singapore. Never choose a region silently.

**OIDC Web-only additional parameters:**

| Parameter | Required | Default | Description |
|---|---|---|---|
| `browserType` | No | `.authSession` | `.authSession`, `.ephemeralAuthSession`, `.sfViewController`, or `.nativeBrowserApp` |
| `acrValues` | No | _(none)_ | Optional ACR values string — omit entirely if not provided |

Present `callbackTier` options (Journey and DaVinci only):
- **Basic** — `NameCallback`, `PasswordCallback`, `TextOutputCallback`, `ChoiceCallback` (Journey) / `TextCollector`, `PasswordCollector`, `SubmitCollector`, `LabelCollector`, `FlowCollector` (DaVinci). Minimal dependencies.
- **Standard** — Everything in Basic plus: attribute callbacks, FIDO, Protect, Device Binding/Profile, SelectIdp, T&C, KBA, PollingWait, ConsentMapping. No third-party social SDKs.
- **Full fat** — Everything in Standard plus `IdpCallback`/`IdpCollector`/`SocialCollectorView` (social login) and `ReCaptchaEnterpriseCallback`. Requires Facebook, Google, and ReCaptcha Enterprise SPM dependencies.

**Validation rules:**
- `redirectUri` must be an absolute URI with either `https` or an app-owned custom scheme, never `http`. An HTTPS URI must have a host. For OIDC Web HTTPS, `.authSession`/`.ephemeralAuthSession` require iOS 17.4+ and `webcredentials`; `.sfViewController`/`.nativeBrowserApp` require `applinks` and `OpenURLMonitor`.
- `discoveryEndpoint` must start with `https://` and end with `/.well-known/openid-configuration`. If the user provides a base AM URL, construct `<serverUrl>/oauth2/<realm>/.well-known/openid-configuration` and confirm.
- `scopes` must include `openid`. If missing, prepend it and warn.
- `serverUrl` (Journey only) must start with `https://` and have no trailing `/`.

**Step W2b — Recognize add-on gate** (Journey flow only). PingOne Recognize (face biometrics) is an add-on, separate from the three tiers. Read [references/recognize.md](references/recognize.md) and run its **Question gate** (section 1): ask whether the app will use Recognize and, if so, have the user set the **Registry credential** — or confirm it is already set up — before continuing. If the answer is no or "skip", set `recognize = false` and move on. Never ask for, accept, or handle the credential itself.

**Step W3 — Confirm and generate.** Summarise collected values in a short table (include `Recognize: yes/no` for Journey), ask "Ready to generate — does this look right?", then proceed on confirmation.

---

### Parameters (with-args invocation)

| Parameter | Syntax | Purpose |
|---|---|---|
| `create-sample` | `create-sample "<description>"` | Generate a complete runnable sample app |
| `app-name` | `app-name "<name>"` | Set the app name. Defaults to `"MyApp"` if omitted. |
| `output-path` | `output-path "<path>"` | Write files to disk. If omitted, print inline. |
| `--manifest` | `--manifest "<path>"` | Path to a Journey Node Manifest JSON (`.ping/journey-manifest.<Name>.json`). When provided, `callbackUnion` and per-node `emitsCallbacks` resolve through [assets/sdk-capabilities.json](assets/sdk-capabilities.json) by `type` and drive callback view generation — overrides tier inference. |

### `create-sample "<description>"`

1. **Analyse** the description — identify flow type(s), modules, and implied screens.
2. **Journey manifest check** — if the flow type is `journey` (or could be) and no `--manifest` arg was given:
   - Look for `.ping/journey-manifest.*.json` in the working directory.
   - If exactly one match exists, load it. If multiple manifest files are found, ask the user to select a file by path and do not merge or silently choose one. Treat the selected file's `callbackUnion` as an exact set that replaces tier closure. Resolve each non-Recognize name through `flows.journey` in [assets/sdk-capabilities.json](assets/sdk-capabilities.json) by `type`; reject unknown names. Run the Recognize gate for any Recognize name: `recognize = false` discards every Recognize entry. After a successful gate, normalize wire-level `PingOneRecognizeCallback` to both concrete callbacks, but preserve an exact Enroll-only or Authenticate-only set. Set the other configuration from the manifest. Do **not** infer callbacks from node type names.
   - If not found, continue and emit a warning after collecting parameters: *"No Journey Node Manifest found — callback generation is tier-based, not ground truth. Run `/ping-orchestration` to produce a manifest for an exact match."*
3. **Journey export offer** — if the flow type is `journey`, no manifest was loaded, and the user has not provided an export, ask:
   > "Do you have a Journey export JSON? I can analyse it and tailor the sample to exactly the callbacks your Journey uses."
   If provided, run Section 13 before proceeding. Use its output to determine `callbackTier` and screens.
   **Recognize gate** — if the flow type is `journey`, run the Question gate in [references/recognize.md](references/recognize.md) (section 1) before generating.
4. **Ask one clarifying question** only if the flow type is genuinely ambiguous. Collect required parameters for the detected flow type (see W2 table and batches) in separate `AskUserQuestion` calls of at most four questions each, with an explicit "Use placeholders" option.
5. **Resolve the app name** from `app-name` or use `"MyApp"`.
6. **Generate** using the template files in `assets/`. Substitute all `PLACEHOLDER_*` tokens (see table below). Use `@Observable @MainActor` ViewModels — never `ObservableObject`/`@Published`. Apply Ping Identity branding (Section 11).

   **OIDC Web flow** — read and substitute:
   `App.swift.oidc.template`, `AppOidc.swift.template`, `OidcLoginViewModel.swift.template`, `ContentView.swift.oidc.template`, `LoginView.swift.oidc.template`, `AuthenticatedView.swift.oidc.template`, `Theme.swift.template`.
   Set `PLACEHOLDER_OIDC_BROWSER_TYPE` from the selected browser. Retain URL-forwarding marker blocks only for `.sfViewController`/`.nativeBrowserApp` (custom scheme or HTTPS); retain native-activation marker blocks only for `.nativeBrowserApp`. Retain the conditional `PingBrowser` import if either group remains. Auth sessions receive redirects directly from the OS and must not gain `OpenURLMonitor` forwarding.

   **Journey flow** — read and substitute:
   `App.swift.journey.template`, `AppJourney.swift.template`, `JourneyLoginViewModel.swift.template`, `ContentView.swift.journey.template`, `LoginView.swift.journey.template`, `AuthenticatedView.swift.journey.template`, `ContinueNodeView.swift.journey.template`, `Theme.swift.template`

   Load [assets/sdk-capabilities.json](assets/sdk-capabilities.json). Without an exact manifest/export callback set, **expand tiers by rank from the manifest**: select `flows.journey` entries whose `minimumTier` is at or below `callbackTier` (`basic` < `standard` < `full`). An exact callback set replaces that closure; select only its resolved entries after applying the gate rules above. Copy each selected non-null `template` plus every `supportTemplates` file; `HiddenValueCallback` has no view file but its selected entry generates an `EmptyView()` case. Remove every unselected case, self-advancing reference, template, import, and product unless shared with a selected capability.

   In `ContinueNodeView.swift.journey.template`, derive all placeholder expansions from those same entries: union `imports`, generate cases by `type`, and put only entries with `selfAdvancing: true` into the self-advancing checks. Order cases with `dispatchBefore` edges: a subclass such as `SuspendedTextOutputCallback` must precede `TextOutputCallback`; do not rely on manifest listing order. When FIDO authentication is selected, replace both FIDO fallback/Conditional UI markers with the SDK-property checks; otherwise retain `false`. Pass `isConditionalMediationActive` to the real `NameCallbackView` or `ValidatedUsernameCallbackView`, and `resumeURL`/`onResume` to `SuspendedTextOutputCallbackView`. Union `products` into SPM dependencies and satisfy every `requires` item. Do not generate higher-tier or unselected types.

   **Recognize add-on** — inclusion always requires completed gate success (`recognize = true`). For general opt-in during ordinary tier generation, add both `minimumTier: "addon"` entries. For an exact set, include only its concrete Recognize entries, except gated wire-level `PingOneRecognizeCallback`, which normalizes to both. `recognize = false` always means no Recognize views, cases, imports, products, or camera setting. Follow [references/recognize.md](references/recognize.md) section 4; add-ons never join ordinary tier expansion.

   **DaVinci flow** — read and substitute:
   `App.swift.davinci.template`, `AppDaVinci.swift.template`, `DaVinciLoginViewModel.swift.template`, `ContentView.swift.davinci.template`, `LoginView.swift.davinci.template`, `AuthenticatedView.swift.davinci.template`, `CollectorNodeView.swift.davinci.template`, `Theme.swift.template`

   **Expand tiers by rank from [assets/sdk-capabilities.json](assets/sdk-capabilities.json)** as above, selecting from `flows.davinci`. Copy each selected `template` and all `supportTemplates`; derive dispatcher cases by `type`, imports, self-advancing checks, SPM products, and requirements from the same entries.

   When `IdpCollector` is selected, retain the social marker-block contents in `DaVinciLoginViewModel.swift.template` and `App.swift.davinci.template`; remove those blocks for Basic and Standard. Apply the same Full-only rule to native social imports/redirects in `App.swift.journey.template`; always retain its suspended-resume deep-link forwarding. In `CollectorNodeView.swift.davinci.template`, replace the collector-case, import, and self-advancing markers from the selected entries. `PollingCollectorView` receives `onStart`; `SuspendedTextOutputCallbackView` never receives ordinary `onNext`. Keep every generated child under `.id(ObjectIdentifier(callbackOrCollector as AnyObject))` as in the dispatcher templates so new SDK objects never reuse `@State`.

7. **Deliver:**
   - With `output-path`: read [assets/project-scaffolding.md](assets/project-scaffolding.md) and follow Steps 0–G exactly. For SPM products per flow type, see Step C in that document.
   - Without `output-path`: print every file inline with a `// --- <Filename>.swift ---` header.

### Template Placeholders

| Placeholder | Replaces with |
|---|---|
| `PLACEHOLDER_APP_NAME` | Resolved app name (e.g. `PingDemo`) |
| `PLACEHOLDER_APP_NAME_UPPER` | Upper-cased app name (e.g. `PINGDEMO`) — used in Keychain account key construction |
| `PLACEHOLDER_CLIENT_ID` | `clientId` value |
| `PLACEHOLDER_REDIRECT_URI` | `redirectUri` value |
| `PLACEHOLDER_OIDC_BROWSER_TYPE` | OIDC Web only: selected browser case, including its leading dot |
| `PLACEHOLDER_OIDC_BROWSER_IMPORT_BEGIN` / `PLACEHOLDER_OIDC_BROWSER_IMPORT_END` | OIDC Web only: retain `import PingBrowser` when URL forwarding or native activation remains; remove markers and content otherwise |
| `PLACEHOLDER_OIDC_URL_HANDLING_BEGIN` / `PLACEHOLDER_OIDC_URL_HANDLING_END` | OIDC Web only: retain `.onOpenURL` forwarding for `.sfViewController`/`.nativeBrowserApp`; remove for both auth-session types |
| `PLACEHOLDER_OIDC_NATIVE_ACTIVATION_BEGIN` / `PLACEHOLDER_OIDC_NATIVE_ACTIVATION_END` | OIDC Web only: retain scene-phase state and activation handling for `.nativeBrowserApp`; remove for all other browser types |
| `PLACEHOLDER_DISCOVERY_ENDPOINT` | `discoveryEndpoint` value |
| `PLACEHOLDER_SCOPES` | Scopes as comma-separated quoted strings for `Set([...])` (e.g. `"openid", "profile", "email"`) |
| `PLACEHOLDER_SERVER_URL` | `serverUrl` (Journey only) |
| `PLACEHOLDER_REALM` | `realm` (Journey only) |
| `PLACEHOLDER_COOKIE_NAME` | `cookieName` (Journey only) |
| `PLACEHOLDER_JOURNEY_NAME` | `journeyName` (Journey only, default `"Login"`) |
| `PLACEHOLDER_ACR_VALUES_LINE` | DaVinci/OIDC: replace the full marker line with `oidcConfig.acrValues = "..."` in AppDaVinci or `oidcValue.acrValues = "..."` in AppOidc; remove the full line if not provided |
| `PLACEHOLDER_SOCIAL_IDP_IMPORT_BEGIN` / `PLACEHOLDER_SOCIAL_IDP_IMPORT_END` | DaVinci Full only: retain `import PingExternalIdP` between the markers; remove markers and content below Full |
| `PLACEHOLDER_SOCIAL_IDP_VALIDATION_BEGIN` / `PLACEHOLDER_SOCIAL_IDP_VALIDATION_END` | DaVinci Full only: retain the social resume-request validation bypass; remove markers and content below Full |
| `PLACEHOLDER_SOCIAL_BROWSER_IMPORT_BEGIN` / `PLACEHOLDER_SOCIAL_BROWSER_IMPORT_END` | Full Journey/DaVinci only: retain `UIKit`, `PingBrowser`, Google, and Facebook imports; remove markers and content below Full |
| `PLACEHOLDER_SOCIAL_NATIVE_IMPORTS_BEGIN` / `PLACEHOLDER_SOCIAL_NATIVE_IMPORTS_END` | Journey Full equivalent native social import block; remove below Full |
| `PLACEHOLDER_SOCIAL_URL_HANDLING_BEGIN` / `PLACEHOLDER_SOCIAL_URL_HANDLING_END` | Full Journey/DaVinci only: retain Google, then Facebook, then `OpenURLMonitor` redirect forwarding; remove below Full |
| `PLACEHOLDER_GOOGLE_CLIENT_ID` / `PLACEHOLDER_GOOGLE_SERVER_CLIENT_ID` | Full native Google: provider-issued iOS and server OAuth client IDs |
| `PLACEHOLDER_GOOGLE_REVERSED_CLIENT_ID` | Full native Google URL scheme: exact provider-issued reversed client ID, never a guessed value |
| `PLACEHOLDER_FACEBOOK_APP_ID` / `PLACEHOLDER_FACEBOOK_CLIENT_TOKEN` | Full native Facebook values; generate URL scheme by prefixing the same app ID with `fb` |
| `PLACEHOLDER_KEYCHAIN_ACCOUNT` | Keychain account key — use `"<APP_NAME_UPPER>_ACCESS_TOKEN"` pattern (e.g. `"PINGDEMO_ACCESS_TOKEN"`) |

When the user chose placeholder mode, use these reserved non-credential values:
> - `clientId`: `yourClientId`
> - `redirectUri`: `yourapp://callback`
> - `discoveryEndpoint`: `https://your-tenant.forgeblocks.com/am/oauth2/alpha/.well-known/openid-configuration`
> - Journey `serverUrl`: `https://your-tenant.forgeblocks.com/am`
> - Journey `realm`: `alpha`
> - Journey `cookieName`: `iPlanetDirectoryPro`
> - Journey `journeyName`: `Login`
> - Full native placeholders (reserved, nonsecret, and nonfunctional): Google `yourGoogleClientId`, `yourGoogleServerClientId`, `yourGoogleReversedClientId`; Facebook `yourFacebookAppId`, `yourFacebookClientToken`; Facebook URL scheme `fbyourFacebookAppId`
>
> Use the explicitly selected callback tier; Basic is the default when no manifest or tier was chosen. These are scaffolding inputs, not a claim that the tenant exists.

### Automated Project Creation (when `output-path` is provided)

Read [assets/project-scaffolding.md](assets/project-scaffolding.md) and follow Steps 0–G exactly. Key reminders:
- Use deployment target `18.0`.
- Layout is **flat** — `.xcodeproj`, source dir, and `Config/` are siblings directly under `<output-path>/`.
- `PBXFileSystemSynchronizedRootGroup` means Swift files dropped in the source dir are included automatically.
- Use `project.objects.each` (not `project.root_object.objects`) to iterate all project objects in Ruby scripts.

**Examples:**
```
/ping-orchestration-ios-sdk create-sample "a simple username/password login using Journey"
/ping-orchestration-ios-sdk create-sample "OIDC centralized login with token display and sign-out" app-name "PingDemo" output-path "/Users/me/Dev"
/ping-orchestration-ios-sdk create-sample "Journey login with FIDO passkey registration and biometric auth" app-name "FidoSample"
```

---

# Ping SDK for iOS — Integration Guide

## Naming Conventions for Code Examples

Always use full, descriptive variable and parameter names. Never abbreviate: `vm` → `viewModel`, `cb` → `nameCallback`, `cfg` → `journeyConfig`. This applies to local bindings in `switch` statements and closure arguments (never use `$0`).

## Flow Types — Choose Your Integration Path

**Journey (native/embedded)** — Authentication UI rendered inside your app using SwiftUI views. Ordinary callbacks need no URL forwarding; suspended Journey deep links and Full native social redirects are explicit exceptions handled by the app template.

**OIDC Web (`OidcWebClient`)** — Uses `ASWebAuthenticationSession`, `SFSafariViewController`, or the native browser. Redirect handling depends on browser type and custom-scheme versus HTTPS redirect; see Sections 7–8.

**DaVinci** — Like Journey (native), but uses collectors instead of callbacks. Social IdP collectors (`IdpCollector`) do launch a browser, so wire `onOpenURL` if your DaVinci flow uses them.

## Module Map

Pick only what you need — the SDK is modular:

| Product | Import | When to add |
|---|---|---|
| `PingLogger` | `import PingLogger` | Unified logging |
| `PingStorage` | `import PingStorage` | Keychain token/session storage |
| `PingNetwork` | `import PingNetwork` | HTTP networking primitives |
| `PingCommons` | `import PingCommons` | Shared SDK utilities and types |
| `PingBrowser` | `import PingBrowser` | Centralized login — `BrowserType`, `BrowserMode`, `BrowserLauncher`, `OpenURLMonitor` |
| `PingOrchestrate` | `import PingOrchestrate` | Core engine — `Node`, `ContinueNode`, `SuccessNode`, `FailureNode`, `ErrorNode` |
| `PingDavinciPlugin` | `import PingDavinciPlugin` | `Collector` protocol and DaVinci plugin contracts |
| `PingJourneyPlugin` | `import PingJourneyPlugin` | `Callback` protocol and Journey plugin contracts |
| `PingOidc` | `import PingOidc` | OIDC / OAuth token handling, `User` / `userinfo`, `OidcWebClient` |
| `PingDavinci` | `import PingDavinci` | PingOne DaVinci flows |
| `PingJourney` | `import PingJourney` | PingOne AIC / AM Journey flows and concrete callback types |
| `PingDeviceId` | `import PingDeviceId` | Device identifier collection |
| `PingDeviceProfile` | `import PingDeviceProfile` | `DeviceProfileCallback` in Journey flows |
| `PingDeviceClient` | `import PingDeviceClient` | Device client APIs |
| `PingTamperDetector` | `import PingTamperDetector` | Device integrity and tamper detection |
| `PingExternalIdP` | `import PingExternalIdP` | Social login base — Apple, Google, and Facebook support |
| `PingExternalIdPApple` | `import PingExternalIdPApple` | Native Apple social login |
| `PingExternalIdPGoogle` | `import PingExternalIdPGoogle` | Native Google social login |
| `PingExternalIdPFacebook` | `import PingExternalIdPFacebook` | Native Facebook social login |
| `PingProtect` | `import PingProtect` | PingOne Protect risk signals |
| `PingReCaptchaEnterprise` | `import PingReCaptchaEnterprise` | `ReCaptchaEnterpriseCallback` in Journey flows |
| `PingFido` | `import PingFido` | FIDO2 / WebAuthn callbacks and collectors |
| `PingOath` | `import PingOath` | TOTP / HOTP MFA |
| `PingPush` | `import PingPush` | Push notification MFA |
| `PingAuthMigration` | `import PingAuthMigration` | Legacy ForgeRock authentication migration |
| `PingOneMFA` | `import PingOneMFA` | PingOne MFA integration |
| `PingBinding` | `import PingBinding` | Device binding and signing |
| `PingRecognize` | `import PingRecognize` | Conditional Journey add-on for PingOne Recognize face biometrics; requires the Keyless registry credential — see [references/recognize.md](references/recognize.md) |

## 1 — SDK Package Reference

```swift
.package(url: "https://github.com/ForgeRock/ping-ios-sdk", from: "2.3.0")
```

Add only the products your target needs:

```swift
.product(name: "PingJourney", package: "ping-ios-sdk"),
.product(name: "PingOidc", package: "ping-ios-sdk"),
.product(name: "PingBrowser", package: "ping-ios-sdk"),   // OidcWebClient flows
```

Swift Package Manager is the supported installation method in SDK 2.3.0.

## 2 — Node Type Reference

```swift
// PingOrchestrate — import in any file pattern-matching on nodes

struct FailureNode: Node {
    let cause: Error          // NON-OPTIONAL — use cause.localizedDescription
}
struct ErrorNode: Node {
    let message: String       // NON-OPTIONAL
    let status: Int?
}
struct SuccessNode: Node {
    let session: Session      // NON-OPTIONAL
}
// ContinueNode — more input needed (callbacks for Journey, collectors for DaVinci)
```

**`Node` is NOT `Equatable`** — track state changes via separate Bool flags:
```swift
var isRegistered = false   // set in next() based on returned node type
```

## 3 — Callback Property Types

Journey callback properties are **non-optional Strings**. Do not use `?? fallback`. Basic-tier properties: `NameCallback.name/prompt`, `PasswordCallback.password/prompt`, `TextInputCallback.text/prompt`, `ChoiceCallback.selectedIndex/choices`, `TextOutputCallback.message/messageType`.

**Standard-tier gotchas** (compile errors if guessed wrong): `ValidatedUsernameCallback` → `.username` (NOT `.value`); `ValidatedPasswordCallback` → `.password`; `ConfirmationCallback` → `.options`/`.selectedIndex: Int?`; `TermsAndConditionsCallback` → `.accepted: Bool`; `KbaCreateCallback` → `.selectedQuestion`/`.selectedAnswer`; `SelectIdpCallback` → `.value = provider.provider` (no `.setProvider()`).

Read [references/journey-callbacks.md](references/journey-callbacks.md) for the complete Critical API Facts section before writing any Standard-tier callback view.

## 4 — AppJourney Singleton

Keep one shared `Journey` in a `@MainActor` singleton built with `Journey.createJourney { journeyConfig in … }`: set `serverUrl`, `realm`, `cookie`, and `logger` (`LogManager.standard`), then add the OIDC module with `journeyConfig.module(PingJourney.OidcModule.config) { oidcConfig in … }` (`clientId`, `scopes`, `redirectUri`, `discoveryEndpoint`, `storage`, `logger`). The complete singleton is [assets/AppJourney.swift.template](assets/AppJourney.swift.template).

The `journeyName` collected in the wizard is passed to `journey.start()` at call time:
```swift
node = await AppJourney.shared.journey.start(journeyName)
```

For multi-flow apps (Journey + DaVinci + OIDC Web) and token storage customisation, see [references/advanced-patterns.md](references/advanced-patterns.md).

## 5 — Journey Authentication Flow

### ViewModel and node routing

Use [assets/JourneyLoginViewModel.swift.template](assets/JourneyLoginViewModel.swift.template) and [assets/ContentView.swift.journey.template](assets/ContentView.swift.journey.template). The [Journey authentication flow reference](references/journey-flow.md) contains the ViewModel pattern and top-level node switch. Own the model with `@State`, not `@StateObject`.

### Callback Renderer (`ContinueNodeView`)

`Callback` lives in `PingJourneyPlugin` — import it alongside `PingOrchestrate`. Use `any Callback` in function signatures (Swift 6 existential syntax). Suppress the Next button when `hasSelfAdvancingCallback` (FIDO, Confirmation, Protect, SelectIdp, DeviceBinding callbacks advance themselves).

Use [assets/ContinueNodeView.swift.journey.template](assets/ContinueNodeView.swift.journey.template) as the full implementation reference. Its self-advancing checks still come from the manifest, but mixed FIDO plus username/password nodes keep generic Next for password fallback. **Always read [references/journey-callbacks.md](references/journey-callbacks.md)** before writing any callback view code.

For migration, PingOne MFA, OATH, Push, and native external providers see [references/mfa-and-migration.md](references/mfa-and-migration.md). For Device Client, device identifiers, tamper detection, and Device Profile privacy see [references/device-management.md](references/device-management.md). These are task-specific additions, **not new wizard flow types**. Passkey Conditional UI and device approval are in [references/fido-advanced.md](references/fido-advanced.md).

## 6 — Session Lifecycle

```swift
let user: User? = await AppJourney.shared.journey.journeyUser()

if let user = user {
    let result = await user.userinfo(cache: false)
    switch result {
    case .success(let info):
        info.forEach { key, value in print("\(key): \(String(describing: value))") }
    case .failure(let error):
        print(error.localizedDescription)
    }
}

_ = await AppJourney.shared.journey.signOff()
```

## 7 — App Entry Point and Redirect Integration

**Journey native flows without social or suspended callbacks, DaVinci without social collectors, and OIDC auth sessions** — no `onOpenURL` needed. Both `.authSession` and `.ephemeralAuthSession` receive custom-scheme callbacks directly. On iOS 17.4+ / macOS 14.4+ they also receive HTTPS callbacks directly through `ASWebAuthenticationSession.Callback.https`.

**OIDC Safari/native browser and social IdP callbacks** — forward incoming custom-scheme URLs or HTTPS Universal Links:
```swift
import PingBrowser

ContentView()
    .onOpenURL { url in
        OpenURLMonitor.shared.handleOpenURL(url)
    }
```
For these two browser types, `OpenURLMonitor` matches by **scheme only**, not host/path. HTTPS uses `applinks:<host>`; custom schemes instead use generated Info URL-type settings. Full native social apps also call `GoogleRequestHandler.handleOpenURL` and, if unhandled, `FacebookRequestHandler.handleOpenURL` before `OpenURLMonitor`.

A suspended Journey uses the incoming emailed HTTPS resume URI's `suspendedId`; pass the URL through the app binding to `JourneyLoginViewModel.resume(_:)`, which calls `journey.resume(_:configure:)`. Resume works from any state, including a cold start before any `ContinueNode` exists, so `ContentView` offers an explicit resume action there. Do not call `next()`, log the URL, or invent a resume value. Configure `applinks:` only for the user-supplied actual resume host; the view also accepts the user-pasted original link when deep linking is unavailable.

For `.nativeBrowserApp` only, also observe `scenePhase` and call `BrowserLauncher.currentBrowser.handleAppActivation()` when the app becomes active with a browser in progress. This treats a manual return without a callback as cancellation.

**Generated project settings** — in scaffold projects using `GENERATE_INFOPLIST_FILE = YES`, follow Step D in [assets/project-scaffolding.md](assets/project-scaffolding.md). Auth-session HTTPS redirects require `webcredentials:<host>`; Safari/native HTTPS redirects require `applinks:<host>` and the forwarding above. Register custom URL schemes (and the native-social provider keys) in the supplemental `<AppName>-Info.plist` (project root) named by `INFOPLIST_FILE`, never through `INFOPLIST_KEY_CFBundleURLTypes_*`, which Xcode drops from the built product; do not add `https` as a URL scheme. Never hand-author a file named `Info.plist` or use bracketed xcconfig array syntax.

## 8 — OIDC Web Flow (`OidcWebClient`)

Choose **OIDC Web** when the IDP hosts the login page. Choose **Journey native** (Section 5) when you need credential fields in your app's SwiftUI views.

`authorize()` is `async throws` and returns `Result<User, OidcError>`. Two error channels — `throws` for network/OIDC discovery failures and `Result.failure` for authorization errors. Always handle both in a `do/catch` wrapping a `switch result`.

For the `AppOidc` singleton, `OidcWebClientConfig` API, all five `OidcError` cases, `BrowserType` trade-offs, and ViewModel — read [references/oidc-web-reference.md](references/oidc-web-reference.md). For device grant, PAR, RAR, unified JSON, and OAuth callback errors — read [references/oidc-advanced.md](references/oidc-advanced.md).

## 9 — DaVinci Flow

DaVinci uses **collectors** instead of callbacks. The `@Observable` ViewModel pattern is identical to Journey. Replace `PingJourney.OidcModule` with `PingDavinci.OidcModule`. DaVinci does **not** use `serverUrl`, `realm`, or `cookieName`.

Populate `hasSelfAdvancingCollector` from the selected DaVinci capability entries whose `selfAdvancing` value is `true`; do not maintain a separate type list.

**Critical:** always set `submitCollector.value = submitCollector.id` and `flowCollector.value = flowCollector.id` before calling `next()` — these drive the `actionKey` and `eventType` in the POST body.

For collector behavior, validation, timeout recovery, and session lifecycle — read [references/davinci-collectors.md](references/davinci-collectors.md). Use `AppDaVinci.shared` for the singleton and use the selected templates in `assets/` for the views.

## 10 — Swift 6 Notes

- Mark ViewModels `@MainActor` — correct isolation for `@Observable` properties.
- Use `Task { }` inside `@MainActor` code to bridge into `async` SDK calls.
- Write `any Callback` / `any Collector` in function signatures — required by Swift 6 existential syntax.
- `Node` is not `Equatable`. Track state transitions via Bool flags, not `.onChange(of: node)`.
- Always add `import Foundation` to `@Observable` classes that use `UserDefaults`.

## 11 — Ping Identity Visual Branding

Write [assets/Theme.swift.template](assets/Theme.swift.template) as-is to `<AppName>/Theme.swift` (substitute `PLACEHOLDER_APP_NAME`). Contains: `PingPrimaryButtonStyle`, `PingHeaderView`, `PingTextField`, `PingSecureField`, `FidoIconView`, `ErrorMessageView`, `LoadingOverlay`, `ErrorView`. Key tokens: `Color.pingRed` = `#A31300`, corner radius 15pt (buttons) / 8pt (fields), header padding 32pt, content padding 24pt.

Copy `assets/Logo.imageset/` into `Assets.xcassets/Logo.imageset/` and reference with `Image("Logo")`. Apply `.tint(.pingRed)` to any `Form`.

## 12 — Callback / Collector Tiers

Full tier breakdown with decision guide: [references/callback-tiers.md](references/callback-tiers.md)

[assets/sdk-capabilities.json](assets/sdk-capabilities.json) is the single source for per-type tiers, templates, imports, products, requirements, and self-advancement.

**Summary:** Basic (username/password/choice, no extra SPM) → Standard (adds FIDO, Protect, device binding, T&C, KBA, social IdP browser-based) → Full fat (adds native Apple/Google/Facebook social + ReCaptcha Enterprise). The wizard's `callbackTier` parameter maps directly to these tiers. PingOne Recognize is **not** a tier: it is a separate Journey add-on chosen at the Step W2b gate ([references/recognize.md](references/recognize.md)).

## Common Pitfalls

See [references/common-pitfalls.md](references/common-pitfalls.md) — covers Swift 6 errors, OIDC redirect issues, DaVinci collector gotchas, SPM build errors, and simulator problems.

## 13 — Journey Export Analysis

When the user provides a Journey export JSON, run the full analysis in [references/journey-export-analysis.md](references/journey-export-analysis.md) before writing any code (steps A1–A8: enumerate trees, map nodes→callbacks, inspect scripts, determine tier, extract config).
