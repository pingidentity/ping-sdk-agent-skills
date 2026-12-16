# PingOne Recognize — iOS Journey add-on

PingOne Recognize adds face-biometric enrollment and authentication to a Journey. It is an **optional add-on**, separate from the Basic / Standard / Full tiers: it needs its own SPM product (`PingRecognize`), a camera permission, and a private-registry credential. It works with **Journey flows only** (not DaVinci or OIDC Web), on iOS.

The module wraps the PingOne Recognize mobile SDK (powered by Keyless). The server decides when to enroll or authenticate; the app only runs the ceremony and calls `next()`. Servers: PingOne Advanced Identity Cloud; the SDK README also lists PingAM, so confirm the PingAM version has the PingOne Recognize nodes before promising it.

## 1. Question gate

Run this for Journey flows once the flow type is known and before anything is generated: wizard Step W2b (after the Journey parameters), or in `create-sample` right after the export offer.

**Decide whether to ask question 1:**
- Recognize is **in** — skip question 1, go to question 2 — when the user's own request asks for it, a Journey Node Manifest lists `PingOneRecognizeCallback` (in `callbackUnion` or a node's `emitsCallbacks`), or export analysis finds `PingOneRecognizeEnrollmentNode` or `PingOneRecognizeAuthenticationNode`.
- Recognize is **out** — do not ask — when the flow is DaVinci or OIDC Web, or when a manifest or export is present, names no Recognize node, and the user did not ask for it.
- If the user asked for Recognize but the manifest or export names none, tell them their journey has no Recognize node (so the views would never appear), then ask question 1 normally.

**Question 1 — use Recognize?** (`AskUserQuestion`)

```
"Will this app use PingOne Recognize (face biometric enrollment and authentication)? It is an optional add-on, separate from the Basic / Standard / Full tiers, and it needs a private-registry credential."
Options:
  A) No — leave Recognize out (Recommended)
  B) Yes — add PingOne Recognize
```

A → `recognize = false`, continue. B → question 2.

**Question 2 — Registry credential** (`AskUserQuestion`)

```
"PingRecognize downloads the Keyless SDK from a private Cloudsmith registry. Is the Registry credential already set up on this machine?"
Options:
  A) Yes — it is already set up
  B) Not yet — show me how to set it up
  C) Skip — leave Recognize out for now
```

- **A** → run the read-only check in section 2.3. Mapping found → `recognize = true`, continue. Not found → say you cannot see a `keyless` registry in the SwiftPM configuration, show section 2.2, and ask again with: "Check again", "Continue anyway — I have confirmed it is set up", "Skip". "Continue anyway" sets `recognize = true` and warns that package resolution fails until the credential is in place.
- **B** → show section 2.2, then ask again with "It is set up now" (run the same check as A, with the same three-way follow-up if nothing is found) and "Skip".
- **C** → `recognize = false`, continue. Tell the user they can add Recognize later by following sections 2 and 4.
- **Free-text reply** → treat anything that is not clearly A or C as B (not set up). A pasted key is never a confirmation.

**Never** ask for, accept, repeat, store, or write the credential. Never run `swift package-registry login` for the user, and never suggest the `!` prefix for it: the key would land in this conversation. If the user pastes a key anyway, do not echo it and tell them to rotate it. Show `Recognize: yes` or `Recognize: no` in the final confirmation table.

## 2. Registry credential

### 2.1 What it is

Three different credentials are involved. Only the first is the developer's:

| Credential | Used for | Where it comes from |
|---|---|---|
| **Registry credential** — a Cloudsmith key for the `keyless/partners` repository | Build time: lets SwiftPM download the Keyless SDK | Your regional Keyless dashboard after tenant provisioning ([Europe](https://dash-eu.recognize.keyless.technology/auth), [US](https://dash-us.recognize.keyless.technology/auth), [Australia](https://dash-au.recognize.keyless.technology/auth), [Singapore](https://dash-sg.recognize.keyless.technology/auth)), or the Keyless team |
| Recognize mobile SDK API key | Runtime: configures the Keyless SDK | Set in AIC and delivered to the app in the callback output — the app never configures it |
| Recognize server API key | AIC talking to the Recognize server | Set in AIC |

### 2.2 Set it up — the user runs this in their own Terminal

Get the key first (section 2.1). Close Xcode, then run these in a normal Terminal window, not in this conversation:

```bash
swift package-registry set --global --scope keyless https://swift.cloudsmith.io/keyless/partners/

# Then ONE of these:

# A) Token file (preferred). Paste the key at the silent prompt so it never reaches shell history:
token_file=$(mktemp)    # created owner-only (mode 0600)
printf 'API key: '; read -rs key; printf '\n'
printf '%s' "$key" > "$token_file"; unset key
swift package-registry login https://swift.cloudsmith.io/keyless/partners/ --token-file "$token_file"
rm -f "$token_file"

# B) Inline token (the key is recorded in shell history):
swift package-registry login https://swift.cloudsmith.io/keyless/partners/ --token <your-api-key>
```

- `--global` is required. Without it the mapping is project-local and Xcode never reads it (some published instructions omit it).
- The key is stored in the macOS Keychain, not in a project file. Never commit it.
- Do not use a `.netrc` entry on macOS: SwiftPM there consults only the Keychain.
- Prefer `--token-file`: it keeps the key out of shell history, provided the file is created without typing the key into a command. The block above reads it from a silent prompt, writes it with no trailing newline to an owner-only (`mktemp`, mode 0600) file, and deletes the file after logging in. The `--token` form is the one the Ping documentation shows.
- If `--token` is rejected, the key may be a Cloudsmith user API key rather than an entitlement token; those authenticate with the account name, so try `--username <cloudsmith-account> --password <your-api-key>`.
- Reopen Xcode afterwards.

### 2.3 Check it — read-only and advisory

```bash
grep -l '"keyless"' ~/.swiftpm/configuration/registries.json ~/Library/org.swift.swiftpm/configuration/registries.json 2>/dev/null
```

A printed path means the `keyless` scope is mapped (`~/.swiftpm/configuration` is often a symlink to the Library path). This proves the mapping, not that the key is valid or unexpired; only resolving the package does.

### 2.4 How the SDK uses it

The SDK's `Package.swift` exposes the `PingRecognize` product, and the `keyless.mobile-sdk` dependency, only when a `keyless` registry is configured. So:
- Until it is configured, `PingRecognize` is absent from Xcode's *Choose Package Products*.
- Once it is configured, every project that depends on `ping-ios-sdk` resolves KeylessSDK, so an expired or removed credential can break builds of apps that do not use Recognize.
- Xcode caches the manifest evaluation, so changing the registry setup needs the cache cleared (see Troubleshooting).

### 2.5 CI

Inject the key as a CI secret; never hard-code it. SwiftPM on a CI Mac needs both an `authentication` entry in `registries.json` and a Keychain item (`.netrc` is ignored). The SDK's own `.github/scripts/configure-keyless-registry.sh` shows one way, including how it tells an entitlement token from an API key.

## 3. Server side (AIC)

Configure these in AIC before the app can do anything:
- **PingOne Recognize service** (Native Console → Access Management → realm → Services): server API key secret label and URL; Web SDK authentication service URL and customer name; Mobile SDK host and recognize API key secret label.
- **PingOne Recognize device service**: profile attributes (defaults `pingOneRecognizeDeviceProfiles` and `pingOneRecognizeUserProfile`) and device-profile encryption.
- A journey using the **PingOne Recognize Authentication** and **PingOne Recognize Enrollment** nodes. Outcomes: Success, Client Error, Failure, plus Not Enrolled on the Authentication node. Properties: Generate Client State, Liveness Configuration, Camera Delay.

Both nodes send one `PingOneRecognizeCallback` whose `operationType` is `ENROLL` or `AUTHENTICATE`; the SDK turns it into `PingOneRecognizeEnrollCallback` or `PingOneRecognizeAuthenticateCallback`. The host, API key, and liveness settings arrive in the callback output.

## 4. Generating the add-on

When `recognize = true`:

1. **Views** — copy [assets/callbacks/RecognizeEnrollCallbackView.swift.template](../assets/callbacks/RecognizeEnrollCallbackView.swift.template) and `RecognizeAuthenticateCallbackView.swift.template` as they are (no placeholders).
2. **`ContinueNodeView`** — add to the three placeholders in `ContinueNodeView.swift.journey.template`, after the tier's own entries:

   ```swift
   // PLACEHOLDER_TIER_IMPORTS
   import PingRecognize

   // PLACEHOLDER_SELF_ADVANCING_TYPES
   callback is PingOneRecognizeEnrollCallback ||
   callback is PingOneRecognizeAuthenticateCallback ||

   // PLACEHOLDER_CALLBACK_CASES
   case let recognizeEnrollCallback as PingOneRecognizeEnrollCallback:
       RecognizeEnrollCallbackView(callback: recognizeEnrollCallback, onNext: onNext)
   case let recognizeAuthenticateCallback as PingOneRecognizeAuthenticateCallback:
       RecognizeAuthenticateCallbackView(callback: recognizeAuthenticateCallback, onNext: onNext)
   ```
3. **SPM** — add `PingRecognize` to the product list in Step C of [assets/project-scaffolding.md](../assets/project-scaffolding.md), on top of the tier's products.
4. **Camera permission** — add `INFOPLIST_KEY_NSCameraUsageDescription = <reason shown to the user>` next to the Face ID key (Step D and the Ruby fallback in [assets/project-scaffolding.md](../assets/project-scaffolding.md)).
5. **Resolve and build.** If resolution fails, use the Troubleshooting table.

For an existing app (option B), or when there is no `output-path` (inline output), do not edit a project: print items 3 and 4 as a short "Project setup" note after the generated files.

## 5. How the callbacks behave

- `enroll()` and `authenticate()` return `Result<RecognizeSuccess, Error>`. The views start on appear, cancel on disappear, and call `onNext()` after **both** outcomes so the server receives the result.
- They fill the journey inputs themselves: signed JWT, client state, recognize ID and device public signing key on success; `clientError` (the shared name, such as `CORE_USER_NOT_ENROLLED`) and `clientErrorCode` on failure. Never call `input()` yourself, or the result is submitted twice.
- When the server also sends a client state and the device is not enrolled, `authenticate()` enrolls with it automatically.
- `config.retrieveSelfie = true` (inside `enroll { … }` or `authenticate { … }`) returns the captured frame in `RecognizeSuccess.selfie`; it is never sent to the server.
- Run the ceremony from the main actor with an active view controller on screen.

**Errors.** Failures arrive as `Error`; cast to `RecognizeError`. Its `code` and `name` are the shared cross-platform values, `message` is the readable text, and `sdkCode` is the native Keyless code. Branch on the shared code, not on native codes such as 30003:

```swift
import PingRecognize

func recognizeFailureMessage(for error: Error) -> String? {
    guard let recognizeError = error as? RecognizeError,
          let sharedCode = SharedErrorCode(rawValue: recognizeError.code) else {
        return nil
    }
    switch sharedCode {
    case .sdkUserCancelled:       return "Face scan cancelled"
    case .coreFaceNotMatching:    return "Face did not match"
    case .sdkNoNetworkConnection: return "No network connection"
    case .coreUserLockedOut:      return "Too many attempts. Try again later"
    case .cameraPermissionDenied: return "Camera access is needed to scan your face"
    default:                      return nil
    }
}
```

| Shared code | Name | Meaning |
|---|---|---|
| 1005 | `SDK_USER_CANCELLED` | User cancelled |
| 1006 | `SDK_TIMEOUT` | Timed out |
| 1007 | `SDK_NO_NETWORK_CONNECTION` | No network |
| 2002 | `CAMERA_PERMISSION_DENIED` | Camera access refused |
| 3003 | `CORE_USER_NOT_ENROLLED` | Not enrolled on this device |
| 3004 | `CORE_FACE_NOT_MATCHING` | Face did not match |
| 3007 | `CORE_USER_LOCKED_OUT` | Locked out |
| 4001 | `BIOM_REJECTED` | Biometric rejected |
| 1000 | `SDK_ERROR` | Fallback for unmapped or on-device errors |

Some published examples read `error.code` straight off the failure value, which does not compile (it is `any Error`), and compare against native codes (30003, 30004, …), which never match the shared codes. Do not copy them.

## 6. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `Missing package product 'KeylessSDK'` or `'PingRecognize'` | Registry not configured, or Xcode using a stale manifest evaluation | Finish section 2.2. The user quits Xcode and runs `rm -f ~/Library/Caches/org.swift.swiftpm/manifests/manifest.db*` themselves, then reopens Xcode and re-resolves |
| `PingRecognize` missing from *Choose Package Products* | Same | Same |
| An authentication or authorization error while resolving `keyless.mobile-sdk` | Key invalid, expired, or the other kind | Get a new key, run `login` again; try `--username` / `--password` (section 2.2) |
| Apps that do not use Recognize fail to resolve KeylessSDK | The `keyless` scope is mapped but the key expired | Renew the key, or remove the `keyless` entry from `registries.json` |
| Camera never opens, or the app crashes on launch | `NSCameraUsageDescription` missing, no active view controller, or not on the main actor | Add the key; start the ceremony from the main actor |
| `"operationType" is required` | Journey node misconfigured | Check the PingOne Recognize node in AIC |
| Journey fails after a successful scan | Result submitted twice | Remove manual `input()` calls |
| `swift package resolve` fails with `safe.bareRepository` | Git environment variables injected by the harness | See [references/common-pitfalls.md](common-pitfalls.md) |
