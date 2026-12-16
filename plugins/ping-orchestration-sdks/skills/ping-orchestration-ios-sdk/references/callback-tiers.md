# Callback / Collector Tiers

| Tier | Who it's for |
|---|---|
| **Basic** | Login/password journeys with optional multi-choice prompts. Zero extra dependencies. |
| **Standard** | All common patterns — FIDO, Protect, device binding/profile, T&C, KBA, polling wait, consent, DaVinci display/rich-text fields, polling, and metadata. No third-party native social SDKs. |
| **Full fat** | Matches official PingExample sample app. Adds native social login (Apple, Facebook, Google), ReCaptcha Enterprise, and DaVinci mobile pairing with the public PingOne Mobile SDK. Requires those third-party SDK dependencies. |

**Tier 1 — Basic:** the minimal callback and collector set with no capability-specific SPM products.

**Tier 2 — Standard:** everything in Basic plus common attribute, FIDO, Protect, device, consent, polling, and browser-based social capabilities.

**Tier 3 — Full fat:** everything in Standard plus native social providers and ReCaptcha Enterprise.

**Decision guide:**
```
FIDO / Protect / device binding / T&C / KBA in your journey?
  No  → Basic
  Yes → Native Apple/Google/Facebook social or ReCaptcha?
          No  → Standard
          Yes → Full fat
```

## Manifest-driven selection

**Expand tiers by rank from [assets/sdk-capabilities.json](../assets/sdk-capabilities.json)**: `basic` < `standard` < `full`. Select every capability in `flows.journey` or `flows.davinci` whose `minimumTier` is at or below the chosen rank. Do not copy a separate list of type or file names.

For each selected capability:
- Copy `template` when non-null and copy every `supportTemplates` entry. A null template needs no view file; `HiddenValueCallback` still gets its generated `EmptyView()` dispatcher case.
- Insert all `imports` into the flow dispatcher, add all `products` to the target's SPM dependencies, and satisfy every `requires` item in the generated project.
- Generate its dispatcher case by `type`. Include a type in the self-advancing check only when `selfAdvancing` is `true`.
- For a type with multiple view templates, render the primary template and retain the existing collector `type` discriminator that chooses its supported alternative.

A Journey Node Manifest or export analysis can instead provide an exact callback set that replaces tier closure. Resolve each requested name through the capability manifest's `type`; fail on an unknown name instead of guessing. Add exactly the templates, imports, products, requirements, cases, and self-advancing entries for that set, not the remaining entries in its tier.

Tiers select callbacks and collectors, not migration, OATH/Push clients, external-provider runtime configuration, or device-management products. Those integrations remain explicit tasks; see [migration and MFA](mfa-and-migration.md) and [device management](device-management.md).

**Add-on (not a tier):** `minimumTier: "addon"` entries never join a rank expansion. Manifest/export names trigger the gate; they do not prove inclusion. `recognize = false` excludes every Recognize view, case, import, product, and camera setting. After successful gating, general opt-in or wire-level `PingOneRecognizeCallback` selects both concrete entries, while a concrete Enroll-only or Authenticate-only exact set selects only that entry. Complete the Registry credential check in [recognize.md](recognize.md) and add the camera usage requirement.

For generated-project validation, repeated `--exact-type <type>` arguments supply this exact set directly instead of tier closure. `--select <addon-type>` selects concrete add-ons for ordinary opt-in. Pass `--recognize-gated` only after the gate completed successfully; without it the validator rejects any emitted Recognize artifacts.
