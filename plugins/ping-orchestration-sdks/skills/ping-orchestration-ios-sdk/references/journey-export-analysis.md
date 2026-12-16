# Journey Export Analysis

When the user provides a Journey export JSON (exported from the PingOne / AIC Platform UI), run this analysis before writing any code. The goal is to discover every callback the iOS app must handle so the generated sample is an exact match to the server-side Journey.

## Export Format

```
trees/
  <TreeName>/
    tree/
      nodes      — layout + connections map; each entry has nodeType and connections
      staticNodes — Success / Failure terminal nodes
    nodes        — full config; _type._id is the canonical node class name
    scripts      — JS scripts keyed by UUID, referenced by ScriptedDecisionNode
    innerNodes   — (usually empty; inner trees appear as sibling tree entries)
```

Inner trees appear as separate top-level entries in `trees` and are linked via `InnerTreeEvaluatorNode` (its `tree` field names the inner tree). Analyse every tree, not just the entry tree.

## Analysis Steps

**A1 — Enumerate trees.** List every key in `trees`. Identify the entry tree (referenced from `meta` or inferred as the one not referenced by any `InnerTreeEvaluatorNode`). Mark the rest as inner trees.

**A2 — Collect node types.** For every node in each tree's `nodes` object, record `_type._id`. This is the authoritative node class name.

**A3 — Map to SDK callbacks.**

| `_type._id` | SDK callback / notes |
|---|---|
| `UsernameCollectorNode` | `NameCallback` |
| `PasswordCollectorNode` | `PasswordCallback` |
| `ValidatedUsernameNode` / `ValidatedUsernameNodeV2` | **Purpose-dependent** — `NameCallback` in **authentication** trees; `ValidatedCreateUsernameCallback` + `ValidatedUsernameCallback` in **registration** trees. Derive purpose from journey name / context. **Never assume `ValidatedUsernameCallback` for a login journey.** |
| `ValidatedPasswordNode` | **Purpose-dependent** — `PasswordCallback` in **authentication** trees; `ValidatedCreatePasswordCallback` + `ValidatedPasswordCallback` in **registration / password-reset** trees. |
| `DataStoreDecisionNode` | No UI — server-side credential validation |
| `SessionDataNode` | No UI — reads session token into shared state |
| `WebAuthnRegistrationNode` | `FidoRegistrationCallback` |
| `WebAuthnAuthenticationNode` | `FidoAuthenticationCallback` — modal authentication, and Conditional UI when its callback requests it |
| `InnerTreeEvaluatorNode` | No UI — recurse into the named inner tree |
| `ScriptedDecisionNode` | See A4 — may produce callbacks |
| `MessageNode` | Info message + confirm button; use `message.en` text |
| `ChoiceCollectorNode` | `ChoiceCallback` |
| `AttributeCollectorNode` | `StringAttributeInputCallback` / `BooleanAttributeInputCallback` |
| `KbaCreateNode` | `KbaCreateCallback` |
| `TermsAndConditionsNode` | `TermsAndConditionsCallback` |
| `DeviceProfileNode` | `DeviceProfileCallback` — select its manifest entry and link `PingDeviceProfile` explicitly |
| `DeviceBindingNode` | `DeviceBindingCallback` |
| `DeviceSigningVerifierNode` | `DeviceSigningVerifierCallback` |
| `PingOneProtectInitializeNode` | `PingOneProtectInitializeCallback` |
| `PingOneProtectEvaluationNode` | `PingOneProtectEvaluationCallback` |
| `SelectIdpNode` | `SelectIdpCallback` |
| `SocialProviderHandlerNode` | `IdpCallback` (Full tier); inspect the configured providers for native Apple, Google, or Facebook runtime setup in `mfa-and-migration.md` |
| `PollingWaitNode` | `PollingWaitCallback` |
| `PingOneRecognizeEnrollmentNode` | `PingOneRecognizeEnrollCallback` — **Recognize add-on**, not a tier (see [references/recognize.md](recognize.md)) |
| `PingOneRecognizeAuthenticationNode` | `PingOneRecognizeAuthenticateCallback` — **Recognize add-on**, not a tier |
| `PingOneRecognizeDeviceStorageNode` | No UI — server-side device storage |

**A4 — Inspect scripts.** For each `ScriptedDecisionNode`, look up its `script` UUID in `scripts`. The `script` field is a JSON-encoded string — unescape `\"` and `\\n` before reading. In the decoded JavaScript, look for:

- **Callback construction**: `new NameCallback(...)`, `new PasswordCallback(...)`, `new TextOutputCallback(...)`, `new ConfirmationCallback(...)`, etc. These are sent to the device and must be handled by the iOS app exactly like callbacks from a native node. Add them to the callback list.
- **`callbackFactory` / `action.goTo().withCallbacks()` patterns**: extract every callback class name referenced.
- **Suspension**: if `SuspendedTextOutputCallback` is emitted, select its template and dispatch it before `TextOutputCallback`. Record whether the app should resume only after an external link is opened or after explicit user confirmation.
- **FIDO Conditional UI**: when `WebAuthnAuthenticationNode` uses conditional mediation, record `isConditionalMediationRequested` and `isManualButtonEnabled` handling alongside its modal path; do not infer equivalent DaVinci autofill support.
- **State reads/writes**: `nodeState.get(...)`, `sharedState.get(...)`, `nodeState.putShared(...)` — note keys downstream nodes depend on (e.g. `displayName`, `userName`, `WebAuthenticationDOMException`).
- **Routing-only scripts**: if the script only reads state and sets `outcome`, mark it "server-side routing, no callbacks" — no iOS UI needed.
- **Error state keys**: scripts writing `WebAuthenticationDOMException` feed an error-handling node; no iOS UI is generated from the write itself.

**A5 — Trace the flow.** Follow `connections` from the entry node through all outcomes (including inner tree `true`/`false`) to the Success and Failure static nodes. Identify which paths lead to authentication vs registration.

**A6 — Determine callback tier.**
- Any of `WebAuthnRegistrationNode`, `WebAuthnAuthenticationNode`, `DeviceBindingNode`, `DeviceSigningVerifierNode`, `PingOneProtectInitializeNode`, `PingOneProtectEvaluationNode`, or emitted `SuspendedTextOutputCallback` → **Standard** minimum.
- `SocialProviderHandlerNode` or `IdpCallback` → **Full fat**.
- Otherwise → **Basic**.
- `PingOneRecognizeEnrollmentNode` or `PingOneRecognizeAuthenticationNode` does **not** change the tier. It selects the Recognize add-on: set `recognize = true`, skip the first Recognize question, and run the Registry credential question from [references/recognize.md](recognize.md) (section 1).

**A7 — Extract configuration.**
- `journeyName` — entry tree key in `trees`.
- `relyingPartyDomain` (from `WebAuthnRegistrationNode` / `WebAuthnAuthenticationNode`) → hint for `serverUrl`.
- `origins` — FIDO registered bundle IDs and web origins; warn if the target bundle ID is missing.
- `userVerificationRequirement` — if `REQUIRED`, note biometric/PIN is enforced.

**A8 — Report, then generate.** Output a plain-text summary (tree names, node→callback mapping, identified flows, tier, FIDO origins warnings) before writing any Swift. The identified callbacks form an exact set that replaces tier closure. Resolve every non-Recognize callback through `flows.journey` in [assets/sdk-capabilities.json](../assets/sdk-capabilities.json) by `type`; generate exactly those entries' templates, support templates, imports, products, requirements, self-advancing checks, and `ContinueNodeView` cases. Export Recognize names trigger the gate but do not override it: `recognize = false` emits none. After successful gating, wire-level `PingOneRecognizeCallback` emits both concrete entries; a concrete Authenticate-only or Enroll-only set emits only that entry. Unknown callback types and all unselected artifacts remain excluded.

## Special Cases

**Inner tree as registration fallback.** When `InnerTreeEvaluatorNode` is wired to `failure`/`noDevice` outcomes, the iOS app receives different callback sets on different steps. Distinguish screens by inspecting which callbacks are present in the current `ContinueNode` (e.g. only `FidoAuthenticationCallback` → auth screen; `NameCallback` + `PasswordCallback` → registration form).

**`MessageNode`.** Map to a `TextOutputCallback`-style view showing `message.en` with a single "Continue" button.
