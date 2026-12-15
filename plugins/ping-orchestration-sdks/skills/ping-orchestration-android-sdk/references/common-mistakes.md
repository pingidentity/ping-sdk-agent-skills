# Common Mistakes

| Mistake | Fix |
|---|---|
| `journey.start()` / `.user()` / `.callbacks` / `Logger.STANDARD` unresolved | All are top-level extensions — add explicit imports (see Section 5 import table) |
| Wrong package for advanced callbacks | See `references/callback-reference.md`. e.g. `DeviceBindingCallback` is `com.pingidentity.device.binding.journey`, NOT `com.pingidentity.journey.callback` |
| Wrong property name on callback | See callback table. Common gotchas: `ValidatedUsernameCallback` → `.username`; `TextInputCallback` → `.text`; `ChoiceCallback` → `.selectedIndex`; `TermsAndConditionsCallback` → `.accepted` |
| Wrong suspend method name | `DeviceProfileCallback.collect()`, `DeviceBindingCallback.bind()`, `PingOneProtectInitializeCallback.start()`, `PingOneProtectEvaluationCallback.collect()` |
| `SelectIdpCallback` API wrong | `.providers` (not `.idpList`); `callback.value = idp.provider` (no `.setSelectedIdp()`); display = `idp.provider` (not `idp.type`) |
| `SuccessNode` recomposition loop | Wrap navigation in `LaunchedEffect(Unit)` |
| Auto-advancing callback shows Next button | Set `showNext = false` and wrap in `LaunchedEffect(callback)` |
| `node ==` comparison fails | `Node` has no `equals()` — use `counter: Int` in state |
| HTTP 401 on Ping SDK artifacts | SDK 2.0.0+ is on Maven Central; remove any custom `maven { }` block |
| Wrong MFA artifact IDs | `com.pingidentity.sdks:push` and `:oath` — not `mfa-push`/`mfa-oath` |
| `androidx.browser`/`core` AAR metadata fail | Use the 2.3.0 baseline: AGP 9.2.1 and `compileSdk = 37`; do not carry forward older compile-SDK workarounds |
| K2 compiler crash (`FirIncompatibleClassExpressionChecker`) | Remove the old Kotlin 2.1.21/AGP 8.9.1 workaround; use Kotlin 2.2.10 with AGP 9.2.1 and Gradle wrapper 9.6.1 |
| Catching `IllegalStateException`, or generating caller-side state/PKCE | Missing/mismatched state now fails with `AuthorizeException`; use SDK-generated `SecureRandom` state and S256 PKCE without a custom weak-random workaround |
| Parsing browser redirect query parameters manually | 2.3.0 reads authorization codes and OAuth server errors from the query or fragment; server errors surface in `AuthorizeException` |
| Push expiry always measured from local `createdAt` | Use `PushNotification.expired`: valid server `sentAt` wins; missing, malformed, non-finite, zero, or negative timestamps fall back to `createdAt` |
| DaVinci phone prefill loses its extension UI | Preserve `extensionLabel`; prefill also populates `countryCode`, `phoneNumber`, and `extension`. Render extension input from `showExtension` and retain `extensionLabel` |
| Catching `MissingFieldException` from `ErrorNode.details()` | 2.3.0 returns decodable entries and skips malformed ones; missing/empty/no-valid details return an empty list without that exception |
| Branching Recognize on native Keyless codes | Branch on `RecognizeException.code`, `.name`, or shared `SharedErrorCode`; reserve native `sdkCode` for diagnostics. Constructor fields are `(code, name = null, message, sdkCode = null, debuggingInfo, cause = null)` |
| Adding security/toolchain dependency pins blindly | Upgrade to SDK 2.3.0. Signals is 5.4.1; commons-codec is 1.23.0 and Bouncy Castle build pins are 1.87—not universal app dependencies. See [the release matrix](release-2.3.md) |
| Missing `gradle.properties` | Add `android.useAndroidX=true` + `android.enableJetifier=true` at project root |
| `menuAnchor()` deprecation | Use `Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable)` |
| DaVinci vs Journey Oidc import conflict | `com.pingidentity.davinci.module.Oidc` vs `com.pingidentity.journey.module.Oidc` |
| `PingTextField` name clash | Color constant and composable can't share the same name — composable is `PingTextFieldBranded` |
| `PingLoadingOverlay` not covering screen | Uses `fillMaxSize()` — must be top sibling in `Box(Modifier.fillMaxSize())` |
| AAPT error: `style/Theme.Material3.DayNight.NoActionBar` not found | Use `Theme.AppCompat.Light.NoActionBar` as the XML theme parent — Material3 XML theme requires an extra library not in the default dependency set |
| AAPT error: `mipmap/ic_launcher` not found | Scaffolded projects have no mipmap dirs — set `android:icon="@drawable/ping_logo"` and `android:roundIcon="@drawable/ping_logo"` in AndroidManifest.xml |
