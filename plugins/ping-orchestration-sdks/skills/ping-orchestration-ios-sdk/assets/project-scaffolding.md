# Automated Project Creation — Steps 0–G

Read this file when `output-path` is provided in a `create-sample` invocation or when the user asks for Xcode project scaffolding.

---

## Step 0 — Detect XcodeBuildMCP and choose a scaffolding path

Before Step A, decide which of three scaffolding paths to take:

1. **The specific scaffolding MCP tool is loaded.** Look for `mcp__xcodebuildmcp__scaffold_ios_project`, not just any tool whose name starts with `mcp__xcodebuildmcp__`. Having other MCP tools is not proof of scaffolding support. If that tool is absent → use the CLI path instead of guessing an MCP call.

2. **Scaffolding MCP tool absent but `xcodebuildmcp` CLI installed.** Check with `which xcodebuildmcp || command -v xcodebuildmcp`. If found → **CLI fallback path**. The same scaffolder is callable as a shell command:
   ```bash
   xcodebuildmcp project-scaffolding scaffold-ios \
     --project-name "<AppName>" \
     --output-path "<output-path>" \
     --bundle-identifier "com.example.<appname-lowercase>" \
     --display-name "<AppName>" \
     --deployment-target 18.0 \
     --marketing-version 1.0.0 \
     --current-project-version 1
   ```
   Run `xcodebuildmcp --help` to discover other subcommands. Prefer this path when the user wants results immediately — registering the MCP server requires a session restart, but the CLI works in the current session.

   > **Important — CLI output layout may differ from MCP.** After running the CLI, **immediately run `ls <output-path>`** to determine which layout was produced before continuing:
   > - **Flat layout** (MCP-style): `<AppName>.xcodeproj` + `<AppName>/` source dir as siblings. Proceed with Step B as written.
   > - **Workspace + SPM package layout** (common with CLI): `<AppName>.xcworkspace` + `<AppName>Package/` as siblings. Use **Step B-Workspace** below instead of Step B.

3. **Neither the scaffolding MCP tool nor CLI.** Ask the user with `AskUserQuestion`:

   - **Install XcodeBuildMCP (recommended)** — guide the user to install once, then re-run. Run from a fresh terminal:
     ```bash
     claude mcp add XcodeBuildMCP -- npx -y xcodebuildmcp@latest mcp
     ```
     Prerequisites: macOS 14.5+, Xcode 16+, Node 18+. After install, the user must restart this Claude Code session for the MCP tools to register, then re-invoke the same command.
     Source: https://xcodebuildmcp.com/docs/clients

   - **Use the Ruby `xcodeproj` gem fallback** — proceed without MCP or CLI. Requires the gem (`gem install xcodeproj`, version `>= 1.26.0`). Use Step A-Fallback below.

   Do not silently choose. If the user picks install-and-restart, halt execution after printing the install command.

---

## Output layout produced by the scaffolder

The scaffolder writes everything **directly into `<output-path>/`** — there is no `<AppName>/` parent directory wrapping the project:

```
<output-path>/
├── <AppName>.xcodeproj/      ← NOT under <AppName>/
├── <AppName>/                ← Swift source files go here
│   ├── Assets.xcassets/
│   └── (Swift files)
├── <AppName>UITests/
├── Config/
│   ├── Shared.xcconfig
│   ├── Debug.xcconfig
│   ├── Release.xcconfig
│   ├── Tests.xcconfig
│   └── <AppName>.entitlements
└── <AppName>Package/         ← deleted in Step B
```

So:
- `.xcodeproj` lives at `<output-path>/<AppName>.xcodeproj`
- Source files go in `<output-path>/<AppName>/`
- Config files go in `<output-path>/Config/`
- Ruby helper scripts go in `<output-path>/`

If the scaffolder's behaviour changes in a future release, run `ls <output-path>` after Step A and verify the layout before continuing.

---

## Step A — Scaffold the Xcode project (MCP path)

```
mcp__xcodebuildmcp__scaffold_ios_project(
  projectName: "<AppName>",
  outputPath: "<output-path>",
  bundleIdentifier: "com.example.<appname-lowercase>",
  displayName: "<AppName>",
  deploymentTarget: "18.0",
  marketingVersion: "1.0.0",
  currentProjectVersion: "1"
)
```

---

## Step A-Fallback — Scaffold the Xcode project (Ruby `xcodeproj` gem path)

Use only when XcodeBuildMCP is unavailable. First confirm the gem version:

```bash
ruby -rxcodeproj -e 'puts Xcodeproj::VERSION' || gem install xcodeproj
```

Write `<output-path>/scaffold.rb` and run with `ruby <output-path>/scaffold.rb`:

```ruby
require 'xcodeproj'
require 'fileutils'

APP        = "<AppName>"
BUNDLE_ID  = "com.example.<appname-lowercase>"
OUTPUT     = File.expand_path("<output-path>")
PROJECT_DIR = OUTPUT
SOURCE_DIR  = File.join(OUTPUT, APP)
CONFIG_DIR  = File.join(OUTPUT, "Config")

FileUtils.mkdir_p([SOURCE_DIR, CONFIG_DIR])

File.write(File.join(CONFIG_DIR, "Shared.xcconfig"), <<~XCCONFIG)
  IPHONEOS_DEPLOYMENT_TARGET = 18.0
  SWIFT_VERSION = 6.0
  PRODUCT_BUNDLE_IDENTIFIER = #{BUNDLE_ID}
  GENERATE_INFOPLIST_FILE = YES
  INFOPLIST_KEY_UILaunchScreen_Generation = YES
  INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES
  INFOPLIST_KEY_NSFaceIDUsageDescription = This app uses Face ID for biometric authentication.
  CODE_SIGN_ENTITLEMENTS = Config/#{APP}.entitlements
XCCONFIG

File.write(File.join(CONFIG_DIR, "#{APP}.entitlements"), <<~PLIST)
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0"><dict/></plist>
PLIST

project = Xcodeproj::Project.new(File.join(PROJECT_DIR, "#{APP}.xcodeproj"),
                                 false,
                                 Xcodeproj::Constants::DEFAULT_OBJECT_VERSION)
project.root_object.attributes['LastUpgradeCheck'] = '1600'

config_group = project.new_group('Config', 'Config')
xcconfig_ref = config_group.new_reference('Shared.xcconfig')
config_group.new_reference("#{APP}.entitlements")

target = project.new_target(:application, APP, :ios, '18.0')
target.build_configurations.each do |bc|
  bc.base_configuration_reference = xcconfig_ref
end

# Xcode 16 PBXFileSystemSynchronizedRootGroup — auto-syncs the source folder
sync = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
sync.path = APP
sync.source_tree = '<group>'
project.main_group << sync
target.file_system_synchronized_groups ||= []
target.file_system_synchronized_groups << sync

project.save
puts "Scaffolded #{APP}.xcodeproj at #{PROJECT_DIR}"
```

After this script runs, the project layout matches what XcodeBuildMCP would have produced (minus the local `<AppName>Package`). Skip Step B's `rm` of the local package. Continue with Step C onward.

Fallback **Step E replacement** — instead of `mcp__xcodebuildmcp__resolve_package_dependencies`, run:
```bash
if [ -d "<output-path>/<AppName>.xcworkspace" ]; then
  xcodebuild -resolvePackageDependencies \
    -workspace "<output-path>/<AppName>.xcworkspace" \
    -scheme "<AppName>"
else
  xcodebuild -resolvePackageDependencies \
    -project "<output-path>/<AppName>.xcodeproj" \
    -scheme "<AppName>"
fi
```

Fallback **Step G replacement** (see Step G for dynamic simulator detection):
```bash
if [ -d "<output-path>/<AppName>.xcworkspace" ]; then
  xcodebuild build \
    -workspace "<output-path>/<AppName>.xcworkspace" \
    -scheme "<AppName>" \
    -destination "platform=iOS Simulator,name=$SIM_NAME,OS=latest"
else
  xcodebuild build \
    -project "<output-path>/<AppName>.xcodeproj" \
    -scheme "<AppName>" \
    -destination "platform=iOS Simulator,name=$SIM_NAME,OS=latest"
fi
```

---

## Step B — Delete scaffold artifacts that conflict with the app

```bash
rm -rf "<output-path>/<AppName>Package"
rm -rf "<output-path>/<AppName>.xcworkspace"
rm -f  "<output-path>/<AppName>/<AppName>App.swift"
```

---

## Step B-Workspace — Workspace + SPM package layout (CLI variant)

Use this step **only** when `ls <output-path>` shows `<AppName>.xcworkspace` and `<AppName>Package/` rather than a flat `.xcodeproj`. This layout is produced by some `xcodebuildmcp` CLI versions.

**Layout produced by CLI:**
```
<output-path>/
├── <AppName>.xcworkspace/
├── <AppName>/                     ← app target source (keep)
│   ├── Assets.xcassets/
│   └── <AppName>App.swift         ← delete this
├── <AppName>Package/              ← local SPM package — delete entirely
└── Config/
```

**Adaptation steps:**

1. Delete the local SPM package and scaffolded app entry:
   ```bash
   rm -rf "<output-path>/<AppName>Package"
   rm -f  "<output-path>/<AppName>/<AppName>App.swift"
   ```

2. In Step C, open `<output-path>/<AppName>.xcodeproj` (embedded in the workspace) in `add_spm_deps.rb` — the xcodeproj gem opens the `.xcodeproj`, not the `.xcworkspace`. Skip the local-feature-product removal loop because its wrapper package has already been deleted. Add `ping-ios-sdk` and selected products exactly as in Step C.

3. Assets live in the app target (`<output-path>/<AppName>/Assets.xcassets/`), **not** in a package. In Step F, resolve `SKILL_ASSETS` and copy the logo to that app-target asset catalog as documented there. Reference it with `Image("Logo")`, not `Image("Logo", bundle: .module)`.

Workspace adaptation ends here. Continue with **Step C**, then follow the normal **C → D → E → F → G** sequence: add dependencies, run Step D's OIDC/native-provider/Recognize xcconfig and entitlement configuration, resolve packages in Step E (using `.xcworkspace` when present), write Swift sources and logo in Step F, and build in Step G. Do not resolve or build during this adaptation. If Step E resolution fails with `safe.bareRepository is 'explicit'`, see the SPM pitfall in [references/common-pitfalls.md](../references/common-pitfalls.md).

---

## Step C — Add ping-ios-sdk SPM dependency and remove local-package wiring

Write a Ruby script to `<output-path>/add_spm_deps.rb` and run it with `ruby <output-path>/add_spm_deps.rb`.

The script must:
1. Open `<output-path>/<AppName>.xcodeproj` with `xcodeproj` (flat layout — no nested `<AppName>/` directory)
2. **Remove the local `<AppName>Feature` product dependency completely.** Match by **`product_name == "<AppName>Feature"` OR (`package` is nil AND `product_name` contains `"Feature"`)** — the local-package products have no `package` reference. For each match, remove:
   - The reference from every target's `packageProductDependencies` array (app target AND UITests target)
   - The corresponding `PBXBuildFile` entry from each target's frameworks build phase
   - The standalone `XCSwiftPackageProductDependency` block itself
3. Add the remote `ping-ios-sdk` package (`https://github.com/ForgeRock/ping-ios-sdk`, `upToNextMajorVersion >= 2.3.0`)
4. Link **only the products the flow actually needs** (the base list plus the selected capability manifest expansion below)
5. Save the project

After running the script, **immediately verify with a dry build**:
```bash
xcodebuild -project "<output-path>/<AppName>.xcodeproj" -scheme "<AppName>" -showBuildSettings >/dev/null 2>&1 \
  || echo "Project file is malformed — re-check Feature-product cleanup"
```

If a real build still complains about `Missing package product '<AppName>Feature'`, search manually:
```bash
grep -n "<AppName>Feature" <output-path>/<AppName>.xcodeproj/project.pbxproj
```
Every printed line must be deleted. Common straggler: standalone `XCSwiftPackageProductDependency` blocks at the end of the object table.

**Flow products and manifest expansion:**

Start with the base products for the flow:

| Flow | Base products to link |
|---|---|
| Journey | `PingJourney`, `PingOidc`, `PingOrchestrate`, `PingLogger`, `PingJourneyPlugin`, `PingStorage` |
| OIDC Web | `PingOidc`, `PingBrowser`, `PingStorage`, `PingLogger` |
| DaVinci | `PingDavinci`, `PingDavinciPlugin`, `PingOidc`, `PingOrchestrate`, `PingLogger`, `PingStorage` |

For Journey or DaVinci, load [assets/sdk-capabilities.json](sdk-capabilities.json) and **expand tiers by rank from the manifest**: `basic` < `standard` < `full`. Union the `products` arrays of every selected capability into the base products. An exact Journey Node Manifest or export-analysis callback set selects only matching `type` entries instead of the tier closure. Never add products solely for higher-tier or unselected types.

Also insert each selected entry's `imports` into its flow dispatcher, copy its `template` and `supportTemplates`, generate cases by `type`, derive self-advancing checks from `selfAdvancing`, and satisfy every `requires` item. For example, `DeviceProfileCallback` always adds the explicit `PingDeviceProfile` dependency; `IdpCollector` adds browser handling and its External IdP/browser products.

**Recognize add-on** (Journey flows only): manifest/export names trigger the Step W2b gate but never override it. Include Recognize only when gate completion produced `recognize = true`; `recognize = false` means no views, cases, imports, `PingRecognize` product, or camera setting. General opt-in or gated wire-level `PingOneRecognizeCallback` selects both concrete manifest `addon` entries; an exact concrete-only set keeps only the named entry. `PingRecognize` exists only where the Registry credential is set up — see [references/recognize.md](../references/recognize.md). If package resolution fails after adding it, use that file's Troubleshooting table; do not ask the user for the credential.

**SPM build_file wiring note:** Use `build_file.product_ref = dep` (not `build_file.file_ref = dep`) when wiring SPM product dependencies to a build phase.

---

## Step D — Configure xcconfig and entitlements

Edit `<output-path>/Config/Shared.xcconfig` — append or replace:
```
IPHONEOS_DEPLOYMENT_TARGET = 18.0
INFOPLIST_KEY_NSFaceIDUsageDescription = This app uses Face ID for biometric authentication.
```

When `recognize = true`, also append the camera permission the Recognize ceremony needs (without it the app crashes when the camera opens):
```
INFOPLIST_KEY_NSCameraUsageDescription = This app uses the camera to verify your face.
```

**Keys that `INFOPLIST_KEY_*` cannot express.** Only Xcode's documented keys, such as `NSFaceIDUsageDescription` and `NSCameraUsageDescription`, reach the built `Info.plist` through `INFOPLIST_KEY_*` build settings. Arrays (`CFBundleURLTypes`, `LSApplicationQueriesSchemes`) and provider keys (`GIDClientID`, `FacebookAppID`) are silently dropped, including in numbered forms such as `INFOPLIST_KEY_CFBundleURLTypes_0_CFBundleURLSchemes_0`, and the bracketed `[0]` xcconfig form fails the build with `error: expected to find '=' in macro condition`. Put those keys in a supplemental plist, `<output-path>/<AppName>-Info.plist`, that the target names through `INFOPLIST_FILE`; with `GENERATE_INFOPLIST_FILE = YES`, Xcode merges its generated keys into that file. Keep it at the project root, outside every synchronized folder: `PBXFileSystemSynchronizedRootGroup` copies each file in `<AppName>/` (and in `Config/` for the XcodeBuildMCP scaffold) into the app bundle as a resource, and a file named `Info.plist` there fails with `error: Multiple commands produce Info.plist`.

When the flow needs any such key (an OIDC custom scheme or native social login), write `<output-path>/info_plist.rb` once; the configuration scripts below load it:

```ruby
require 'xcodeproj'

# Merges keys into the supplemental Info plist and points the target's INFOPLIST_FILE at it.
# Arrays are unioned with existing entries; other values replace them.
module InfoPlist
  module_function

  def merge(project_path, target_name, values)
    relative = "#{target_name}-Info.plist"
    path = File.join(File.dirname(File.expand_path(project_path)), relative)
    plist = File.exist?(path) ? Xcodeproj::Plist.read_from_path(path) : {}
    values.each do |key, value|
      current = plist[key]
      plist[key] = value.is_a?(Array) && current.is_a?(Array) ? current | value : value
    end
    Xcodeproj::Plist.write_to_path(plist, path)

    project = Xcodeproj::Project.open(project_path)
    target = project.targets.find { |item| item.name == target_name } or abort("Target #{target_name} not found")
    target.build_configurations.each { |config| config.build_settings['INFOPLIST_FILE'] = relative }
    project.save
  end
end
```

**For OIDC Web flows** — branch on both `redirectUri` and `browserType`:

- A custom scheme is registered as a `CFBundleURLTypes` entry in the supplemental plist (the script below). `.sfViewController` and `.nativeBrowserApp` also retain the `OpenURLMonitor` template block; both auth-session types receive the callback directly and do not.
- An HTTPS URI must have a host. `.authSession` and `.ephemeralAuthSession` need `webcredentials:<host>` and iOS 17.4+ / macOS 14.4+ for `ASWebAuthenticationSession.Callback.https`. They do not use `OpenURLMonitor`.
- HTTPS with `.sfViewController` or `.nativeBrowserApp` needs `applinks:<host>` and the `OpenURLMonitor` template block. The monitor filters by **scheme only**, not host/path. Native browser mode additionally retains scene-phase activation handling.
- Do not register `https` as a custom URL scheme. The HTTPS host must serve the association file required by the selected associated-domain service.

Use the existing `<output-path>/Config/<AppName>.entitlements` for associated domains and the supplemental plist for a custom scheme. Do not create a file named `Info.plist`. Write `<output-path>/configure_oidc_redirect.rb` and run it:

```ruby
require 'uri'
require 'rexml/document'
require_relative 'info_plist'

PROJECT       = "<output-path>/<AppName>.xcodeproj"
TARGET        = "<AppName>"
ENTITLEMENTS  = "<output-path>/Config/<AppName>.entitlements"
REDIRECT_URI  = "<redirectUri>"
BROWSER_TYPE  = "<authSession|ephemeralAuthSession|sfViewController|nativeBrowserApp>"

uri = URI.parse(REDIRECT_URI)
abort("redirectUri must have a scheme") if uri.scheme.to_s.empty?
abort("HTTP redirects are unsupported; use HTTPS or a custom scheme") if uri.scheme == "http"
abort("HTTPS redirectUri must have a host") if uri.scheme == "https" && uri.host.to_s.empty?
browser_types = %w[authSession ephemeralAuthSession sfViewController nativeBrowserApp]
abort("Unknown browserType") unless browser_types.include?(BROWSER_TYPE)

if uri.scheme != "https"
  InfoPlist.merge(PROJECT, TARGET, 'CFBundleURLTypes' => [{ 'CFBundleURLSchemes' => [uri.scheme] }])
else
  service = %w[authSession ephemeralAuthSession].include?(BROWSER_TYPE) ? "webcredentials" : "applinks"
  domain = "#{service}:#{uri.host}"
  document = REXML::Document.new(File.read(ENTITLEMENTS))
  dictionary = document.root.elements['dict']
  elements = dictionary.children.select { |node| node.is_a?(REXML::Element) }
  key_index = elements.index do |node|
    node.name == 'key' && node.text == 'com.apple.developer.associated-domains'
  end
  if key_index
    domains = elements[key_index + 1]
    abort("Associated-domains entitlement must contain an array") unless domains&.name == 'array'
  else
    dictionary.add_element('key').text = 'com.apple.developer.associated-domains'
    domains = dictionary.add_element('array')
  end
  unless domains.elements.to_a('string').any? { |node| node.text == domain }
    domains.add_element('string').text = domain
  end
  formatter = REXML::Formatters::Pretty.new(2)
  formatter.compact = true
  File.open(ENTITLEMENTS, 'w') { |file| formatter.write(document, file) }
end
```

When substituting the OIDC app-entry template, retain URL forwarding only for Safari/native browser modes, retain native activation only for `.nativeBrowserApp`, and retain `import PingBrowser` if either block remains. See the OIDC generation markers in `SKILL.md`.

**For Full Journey or DaVinci native social login**, collect the provider console values in `SKILL.md` before project generation. Substitute the named placeholders; they are configuration inputs, not working defaults. Write and run `<output-path>/configure_native_social.rb`:

```ruby
require 'rexml/document'
require_relative 'info_plist'

facebook_app_id = 'PLACEHOLDER_FACEBOOK_APP_ID'
InfoPlist.merge(
  "<output-path>/<AppName>.xcodeproj",
  "<AppName>",
  'GIDClientID' => 'PLACEHOLDER_GOOGLE_CLIENT_ID',
  'GIDServerClientID' => 'PLACEHOLDER_GOOGLE_SERVER_CLIENT_ID',
  'CFBundleURLTypes' => [
    { 'CFBundleURLName' => 'google', 'CFBundleURLSchemes' => ['PLACEHOLDER_GOOGLE_REVERSED_CLIENT_ID'] },
    { 'CFBundleURLName' => 'facebook', 'CFBundleURLSchemes' => ["fb#{facebook_app_id}"] }
  ],
  'FacebookAppID' => facebook_app_id,
  'FacebookClientToken' => 'PLACEHOLDER_FACEBOOK_CLIENT_TOKEN',
  'FacebookDisplayName' => 'PLACEHOLDER_APP_NAME',
  'LSApplicationQueriesSchemes' => %w[fbapi fb-messenger-share-api]
)

path = "<output-path>/Config/<AppName>.entitlements"
document = REXML::Document.new(File.read(path))
dictionary = document.root.elements['dict']
unless dictionary.elements.to_a('key').any? { |key| key.text == 'com.apple.developer.applesignin' }
  dictionary.add_element('key').text = 'com.apple.developer.applesignin'
  values = dictionary.add_element('array')
  values.add_element('string').text = 'Default'
end
formatter = REXML::Formatters::Pretty.new(2)
formatter.compact = true
File.open(path, 'w') { |file| formatter.write(document, file) }
```

The same `PLACEHOLDER_FACEBOOK_APP_ID` substitution feeds both the app ID and URL scheme, so the scheme is exactly `fb` plus that value and no environment variable is required. Real configuration must supply every non-placeholder provider value before generation. Explicit placeholder mode substitutes the reserved nonsecret values listed in `SKILL.md`; the resulting `fbyourFacebookAppId` scheme and provider IDs reserve local configuration shape only and cannot authenticate. Do not derive or invent Google's reversed client ID: real mode copies the iOS OAuth client's reversed-client-ID value into `PLACEHOLDER_GOOGLE_REVERSED_CLIENT_ID`, while placeholder mode uses the documented reserved value. The generated `com.apple.developer.applesignin` entitlement is the Sign in with Apple capability. Merge it without replacing existing associated domains or other entitlements; do not add Apple URL handlers because Sign in with Apple does not use an app redirect URL.

**For suspended Journey resume links**, use the actual emailed HTTPS URL only. If that URL opens through a configured Universal Link, also merge `applinks:<actual-resume-host>` into the existing associated-domains entitlement once the host is known. Do not invent a resume URL or register the server host before the user supplies it. The template's paste-Link fallback works without adding an associated domain.

**For FIDO flows**, use that same entitlements file and merge any needed `webcredentials:yourdomain.com` / `webcredentials:yourdomain.com?mode=develop` values into its existing `com.apple.developer.associated-domains` array. Do not overwrite domains already added for OIDC.

**For DaVinci mobile-pairing collection**: the Full tier may link `PingOneMFA`, but linking is not initialization. Require the user's environment region choice (North America, Europe, Australia, Canada, or Singapore) and call `PingOneMFA.initialize(geo:)` with that exact choice before calling the collector's `collect()`. Initialization is a documented convention; do not invent a guard that it internally enforces. The template's `selectedRegion` starts nil and has no default; initialization failure offers region correction/retry or explicit cancellation, never Continue without an outcome.

---

## Step E — Resolve SPM packages

MCP path:
```
mcp__xcodebuildmcp__resolve_package_dependencies(
  projectPath: "<output-path>/<AppName>.xcodeproj"
)
```

CLI fallback:
```bash
if [ -d "<output-path>/<AppName>.xcworkspace" ]; then
  xcodebuild -resolvePackageDependencies \
    -workspace "<output-path>/<AppName>.xcworkspace" \
    -scheme "<AppName>"
else
  xcodebuild -resolvePackageDependencies \
    -project "<output-path>/<AppName>.xcodeproj" \
    -scheme "<AppName>"
fi
```

---

## Step F — Write Swift source files

Write every generated `.swift` file to `<output-path>/<AppName>/`. The scaffold uses Xcode 16 `PBXFileSystemSynchronizedRootGroup` — files in this directory are picked up automatically without touching `project.pbxproj`.

**Copy the Ping Identity logo imageset** from the skill's bundled assets — do NOT search for it in DerivedData or other locations. Resolve the active installed skill directory (the directory containing the `SKILL.md` being executed), not a user-specific home path. Claude Code provides that directory as `CLAUDE_SKILL_DIR`; other clients must set it to the active installed skill directory before running these commands:

```bash
SKILL_ASSETS="${CLAUDE_SKILL_DIR:?The active installed skill directory is required}/assets"
DEST="<output-path>/<AppName>/Assets.xcassets/Logo.imageset"
mkdir -p "$DEST"
cp "$SKILL_ASSETS/Logo.imageset/Ping Identity Logo.png" "$DEST/"
cp "$SKILL_ASSETS/Logo.imageset/Contents.json" "$DEST/"
```

---

## Step G — Build and verify

Pick an available iPhone simulator dynamically — never hardcode `iPhone 16`. On Xcode 26+ installs only the latest iPhone family is available:

```bash
SIM_NAME=$(xcrun simctl list devices available -j | python3 -c '
import json, sys, re
data = json.load(sys.stdin)
candidates = []
for runtime, devs in data["devices"].items():
    if "iOS" not in runtime:
        continue
    for d in devs:
        name = d["name"]
        if name.startswith("iPhone") and "Pro" not in name and "Max" not in name and not name.endswith("e"):
            candidates.append(name)
def num(n):
    m = re.search(r"iPhone (\d+)", n)
    return int(m.group(1)) if m else 0
candidates.sort(key=num, reverse=True)
print(candidates[0] if candidates else "iPhone")
')
```

MCP path:
```
mcp__xcodebuildmcp__session_set_defaults(
  projectPath: "<output-path>/<AppName>.xcodeproj",
  scheme: "<AppName>",
  simulatorName: "$SIM_NAME",
  useLatestOS: true
)
mcp__xcodebuildmcp__build_sim({})
```

CLI fallback:
```bash
if [ -d "<output-path>/<AppName>.xcworkspace" ]; then
  xcodebuild build \
    -workspace "<output-path>/<AppName>.xcworkspace" \
    -scheme "<AppName>" \
    -destination "platform=iOS Simulator,name=$SIM_NAME,OS=latest"
else
  xcodebuild build \
    -project "<output-path>/<AppName>.xcodeproj" \
    -scheme "<AppName>" \
    -destination "platform=iOS Simulator,name=$SIM_NAME,OS=latest"
fi
```

Report any compiler errors and fix them before declaring success.

**Verify the built `Info.plist`** when the app registers a custom URL scheme or uses native social login. A key that never reached the product still builds cleanly and only fails at runtime, when the redirect is not delivered to the app. After a successful build, check the built product itself (use `-workspace` in place of `-project` when a workspace exists). Substitute the OIDC custom scheme, or for native social the exact Google reversed client ID and `fb` plus the Facebook app ID, and drop the checks the flow does not need:

```bash
APP_PATH=$(xcodebuild -project "<output-path>/<AppName>.xcodeproj" -scheme "<AppName>" \
  -destination "platform=iOS Simulator,name=$SIM_NAME,OS=latest" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '$1 ~ /^ *CODESIGNING_FOLDER_PATH$/ {print $2; exit}')
INFO_PLIST="$APP_PATH/Info.plist"
SCHEMES=$(plutil -extract CFBundleURLTypes json -o - "$INFO_PLIST")
for scheme in "<custom-redirect-scheme>" "<google-reversed-client-id>" "fb<facebook-app-id>"; do
  case "$SCHEMES" in *"\"$scheme\""*) ;; *) echo "URL scheme $scheme is missing from the built Info.plist" ;; esac
done
for key in GIDClientID GIDServerClientID FacebookAppID FacebookClientToken; do
  plutil -extract "$key" raw -o - "$INFO_PLIST" >/dev/null 2>&1 || echo "$key is missing from the built Info.plist"
done
```

Any line this prints means the supplemental plist did not reach the build: confirm `INFOPLIST_FILE` names `<AppName>-Info.plist` on every build configuration, then rebuild.
