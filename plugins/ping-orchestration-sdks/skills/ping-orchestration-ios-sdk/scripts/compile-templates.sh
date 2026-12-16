#!/usr/bin/env bash

set -uo pipefail

usage() {
    printf 'Usage: %s [--skill <dir>]\n' "$0" >&2
    printf 'Requires PING_SDK_SRC to point at a ping-ios-sdk checkout of the sdkVersion in assets/sdk-capabilities.json.\n' >&2
}

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SKILL_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skill)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            SKILL_DIR=$2
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
        ;;
        *)
            usage
            exit 2
            ;;
    esac
done

if [[ -z ${PING_SDK_SRC:-} || ! -f ${PING_SDK_SRC:-}/Package.swift ]]; then
    printf 'PING_SDK_SRC must name a ping-ios-sdk checkout containing Package.swift.\n' >&2
    exit 2
fi
if [[ ! -d $SKILL_DIR/assets ]]; then
    printf 'Skill assets not found under %s\n' "$SKILL_DIR" >&2
    exit 2
fi

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/ping-ios-template-build.XXXXXX")
export SKILL_DIR PING_SDK_SRC WORK_DIR

if ! python3 -I - <<'PY'
from pathlib import Path, PurePosixPath
import os
import json
import re
import shutil
import sys

sdk = Path(os.environ["PING_SDK_SRC"]).resolve()
skill = Path(os.environ["SKILL_DIR"]).resolve()
work = Path(os.environ["WORK_DIR"]).resolve()
capability_data = json.loads((skill / "assets/sdk-capabilities.json").read_text())
manifest_entries = {
    flow: capability_data["flows"][flow]
    for flow in ("journey", "davinci")
}

def template_name(entry):
    return PurePosixPath(entry["template"]).name.removesuffix(".template") if entry.get("template") else None

sdk_targets = [
    "PingLogger", "PingStorage", "PingNetwork", "PingCommons", "PingBrowser",
    "PingOrchestrate", "PingJourneyPlugin", "PingDavinciPlugin", "PingOidc",
    "PingJourney", "PingDavinci", "PingExternalIdP", "PingExternalIdPApple",
    "PingExternalIdPGoogle", "PingExternalIdPFacebook", "PingFido", "PingBinding",
    "PingDeviceId", "PingDeviceProfile", "PingTamperDetector", "PingOneMFA",
]
flow_dependencies = {
    "OIDCFlow": ["PingOidc", "PingBrowser", "PingStorage", "PingLogger"],
    "JourneyFlow": [
        "PingJourney", "PingOidc", "PingOrchestrate", "PingJourneyPlugin",
        "PingStorage", "PingLogger", "PingExternalIdP", "PingExternalIdPApple",
        "PingExternalIdPGoogle", "PingExternalIdPFacebook", "PingFido", "PingBrowser",
        "PingBinding", "PingDeviceProfile", "PingRecognize",
    ],
    "DaVinciFlow": [
        "PingDavinci", "PingDavinciPlugin", "PingOidc", "PingOrchestrate",
        "PingStorage", "PingLogger", "PingExternalIdP", "PingExternalIdPApple",
        "PingExternalIdPGoogle", "PingExternalIdPFacebook", "PingFido", "PingBrowser",
        "PingBinding", "PingDeviceId", "PingDeviceProfile", "PingOneMFA",
    ],
}

source_roots = {
    "PingLogger": "Logger", "PingStorage": "Storage", "PingNetwork": "Network",
    "PingCommons": "Commons", "PingBrowser": "Browser", "PingOrchestrate": "Orchestrate",
    "PingJourneyPlugin": "JourneyPlugin", "PingDavinciPlugin": "DavinciPlugin",
    "PingOidc": "Oidc", "PingJourney": "Journey", "PingDavinci": "Davinci",
    "PingExternalIdP": "ExternalIdP", "PingExternalIdPApple": "ExternalIdPApple",
    "PingExternalIdPGoogle": "ExternalIdPGoogle", "PingExternalIdPFacebook": "ExternalIdPFacebook",
    "PingFido": "Fido", "PingBinding": "Binding",
    "PingDeviceId": "DeviceId", "PingDeviceProfile": "DeviceProfile",
    "PingTamperDetector": "TamperDetector", "PingOneMFA": "PingOneMFA",
}
for target in sdk_targets:
    root = source_roots[target]
    shutil.copytree(sdk / root, work / root)

manifest = (sdk / "Package.swift").read_text()
target_start = manifest.index("var targets:")
target_end = manifest.index("\nif hasKeylessRegistry", target_start)
target_section = manifest[target_start:target_end]

def target_definition(name):
    match = re.search(r'\.target\(\s*\n\s*name: "' + re.escape(name) + r'"', target_section)
    if not match:
        raise RuntimeError(f"Target {name} not found in {sdk / 'Package.swift'}")
    start = match.start()
    opening = target_section.index("(", match.start())
    depth = 0
    for index in range(opening, len(target_section)):
        char = target_section[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return target_section[start:index + 1]
    raise RuntimeError(f"Unterminated target definition for {name}")

definitions = [target_definition(name) for name in sdk_targets]
products = sdk_targets + ["PingRecognize"] + list(flow_dependencies)
recognize_path = work / "RecognizeStandIn"
recognize_path.mkdir()
shutil.copy2(sdk / "Recognize/Recognize/Recognize.swift", recognize_path / "Recognize.swift")
shutil.copy2(sdk / "Recognize/Recognize/SharedErrorCode.swift", recognize_path / "SharedErrorCode.swift")
(recognize_path / "RecognizeAPI.swift").write_text(r'''import CoreGraphics
import PingJourneyPlugin

public struct RecognizeSuccess: @unchecked Sendable {
    public let signedJwt: String?
    public let clientState: String?
    public let recognizeId: String?
    public let selfie: CGImage?

    public init(signedJwt: String?, clientState: String?, recognizeId: String?, selfie: CGImage?) {
        self.signedJwt = signedJwt
        self.clientState = clientState
        self.recognizeId = recognizeId
        self.selfie = selfie
    }
}

public class RecognizeEnrollConfig: @unchecked Sendable {
    public var retrieveSelfie: Bool = false
    public init() {}
}

public class RecognizeAuthenticateConfig: @unchecked Sendable {
    public var retrieveSelfie: Bool = false
    public init() {}
}

open class PingOneRecognizeEnrollCallback: AbstractCallback, @unchecked Sendable {
    public func enroll(
        _ block: @Sendable (RecognizeEnrollConfig) -> Void = { _ in }
    ) async -> Result<RecognizeSuccess, Error> {
        .failure(RecognizeError("Compile-only stand-in", code: SharedErrorCode.sdkError.rawValue))
    }
}

open class PingOneRecognizeAuthenticateCallback: AbstractCallback, @unchecked Sendable {
    public func authenticate(
        _ block: @Sendable (RecognizeAuthenticateConfig) -> Void = { _ in }
    ) async -> Result<RecognizeSuccess, Error> {
        .failure(RecognizeError("Compile-only stand-in", code: SharedErrorCode.sdkError.rawValue))
    }
}
''')

for flow, destination in (("oidc", "OIDCFlow"), ("journey", "JourneyFlow"), ("davinci", "DaVinciFlow")):
    destination_path = work / "TemplateSources" / destination
    destination_path.mkdir(parents=True)
    flow_templates = sorted((skill / "assets").glob(f"*.{flow}.template"))
    shared_templates = {
        "oidc": ["AppOidc.swift.template", "OidcLoginViewModel.swift.template"],
        "journey": ["AppJourney.swift.template", "JourneyLoginViewModel.swift.template"],
        "davinci": ["AppDaVinci.swift.template", "DaVinciLoginViewModel.swift.template"],
    }
    flow_templates.extend(skill / "assets" / name for name in shared_templates[flow])
    flow_templates.append(skill / "assets/Theme.swift.template")
    for template in flow_templates:
        name = template.name.removesuffix(".template").replace(f".{flow}", "")
        shutil.copy2(template, destination_path / name)

for template in (skill / "assets/callbacks").glob("*.template"):
    if template.name.startswith(("PingOneProtect", "ReCaptchaEnterprise")):
        continue
    shutil.copy2(template, work / "TemplateSources/JourneyFlow" / template.name.removesuffix(".template"))

for template in (skill / "assets/collectors").glob("*.template"):
    if template.name.startswith(("ProtectCollector", "SocialCollector")):
        continue
    shutil.copy2(template, work / "TemplateSources/DaVinciFlow" / template.name.removesuffix(".template"))

placeholder_values = {
    "PLACEHOLDER_APP_NAME_UPPER": "COMPILEHARNESS",
    "PLACEHOLDER_APP_NAME": "CompileHarness",
    "PLACEHOLDER_CLIENT_ID": "compile-client",
    "PLACEHOLDER_REDIRECT_URI": "compileharness://callback",
    "PLACEHOLDER_DISCOVERY_ENDPOINT": "https://example.com/am/oauth2/alpha/.well-known/openid-configuration",
    "PLACEHOLDER_SCOPES": '"openid", "profile", "email"',
    "PLACEHOLDER_SERVER_URL": "https://example.com/am",
    "PLACEHOLDER_REALM": "alpha",
    "PLACEHOLDER_COOKIE_NAME": "iPlanetDirectoryPro",
    "PLACEHOLDER_JOURNEY_NAME": "Login",
    "PLACEHOLDER_KEYCHAIN_ACCOUNT": "COMPILEHARNESS_ACCESS_TOKEN",
    "PLACEHOLDER_OIDC_BROWSER_TYPE": ".authSession",
    "PLACEHOLDER_OIDC_BROWSER_IMPORT_BEGIN": "",
    "PLACEHOLDER_OIDC_BROWSER_IMPORT_END": "",
    "PLACEHOLDER_OIDC_URL_HANDLING_BEGIN": "",
    "PLACEHOLDER_OIDC_URL_HANDLING_END": "",
    "PLACEHOLDER_OIDC_NATIVE_ACTIVATION_BEGIN": "",
    "PLACEHOLDER_OIDC_NATIVE_ACTIVATION_END": "",
    "PLACEHOLDER_SOCIAL_IDP_IMPORT_BEGIN": "",
    "PLACEHOLDER_SOCIAL_IDP_IMPORT_END": "",
    "PLACEHOLDER_SOCIAL_IDP_VALIDATION_BEGIN": "",
    "PLACEHOLDER_SOCIAL_IDP_VALIDATION_END": "",
    "PLACEHOLDER_SOCIAL_NATIVE_IMPORTS_BEGIN": "",
    "PLACEHOLDER_SOCIAL_NATIVE_IMPORTS_END": "",
    "PLACEHOLDER_SOCIAL_BROWSER_IMPORT_BEGIN": "",
    "PLACEHOLDER_SOCIAL_BROWSER_IMPORT_END": "",
    "PLACEHOLDER_SOCIAL_URL_HANDLING_BEGIN": "",
    "PLACEHOLDER_SOCIAL_URL_HANDLING_END": "",
}
for source in (work / "TemplateSources").rglob("*.swift"):
    text = source.read_text()
    text = re.sub(r"(?m)^@main\s*\n", "", text)
    acr_owner = "oidcValue" if source.name == "AppOidc.swift" else "oidcConfig"
    text = text.replace("// PLACEHOLDER_ACR_VALUES_LINE", f'{acr_owner}.acrValues = "compile-acr"')
    for key, value in placeholder_values.items():
        text = text.replace(key, value)
    source.write_text(text)

def lower_camel(name):
    return name[0].lower() + name[1:]

def view_details(path):
    text = path.read_text()
    name = path.name.removesuffix(".swift")
    match = re.search(r"struct\s+" + re.escape(name) + r"\s*:\s*View\s*\{", text)
    if not match:
        raise RuntimeError(f"No SwiftUI View declaration in {path}")
    body = text[match.end():]
    body = body.split("    var body", 1)[0]
    fields = re.findall(r"(?m)^    let\s+(\w+):\s*([^\n=]+)$", body)
    fields.extend(re.findall(r"(?m)^    var\s+(\w+):\s*([^\n=]+?)\s*=", body))
    if not fields:
        raise RuntimeError(f"No initializer fields found in {path}")
    return name, [(field, kind.strip()) for field, kind in fields]

def invocation(view_path, binding, boolean_on_next=False):
    name, fields = view_details(view_path)
    arguments = []
    for field, kind in fields:
        if field == "viewModel":
            arguments.append(f"viewModel: {kind}(callback: {binding})")
        elif field == "shouldValidate":
            arguments.append("shouldValidate: shouldValidate")
        elif field in ("callback", "collector", "field"):
            arguments.append(f"{field}: {binding}")
        elif field == "isConditionalMediationActive":
            arguments.append("isConditionalMediationActive: isConditionalMediationActive")
        elif field == "resumeURL":
            arguments.append("resumeURL: resumeURL")
        elif field == "onResume":
            arguments.append("onResume: onResume")
        elif field in ("onRefresh", "onNext", "onSelected", "onTimeout", "onStart"):
            if field in ("onRefresh", "onStart"):
                arguments.append(f"{field}: {field}")
            elif kind.strip().startswith("(Bool)"):
                arguments.append(f"{field}: onNext")
            elif boolean_on_next:
                arguments.append(f"{field}: {{ onNext(true) }}")
            else:
                arguments.append(f"{field}: onNext")
        else:
            raise RuntimeError(f"Unsupported initializer field {field} in {view_path}")
    return f"{name}({', '.join(arguments)})"

journey_entries = [
    entry for entry in manifest_entries["journey"]
    if template_name(entry) and (work / "TemplateSources/JourneyFlow" / template_name(entry)).is_file()
]
journey_views_by_type = {
    entry["type"]: work / "TemplateSources/JourneyFlow" / template_name(entry)
    for entry in journey_entries
}

def manifest_ordered_views(entries, views_by_type):
    pending = set(views_by_type)
    ordered = []
    while pending:
        available = sorted(
            capability_type for capability_type in pending
            if not any(
                capability_type in next(entry for entry in entries if entry["type"] == other).get("dispatchBefore", [])
                for other in pending if other != capability_type
            )
        )
        if not available:
            raise RuntimeError("Cyclic dispatchBefore contract in capability manifest")
        for capability_type in available:
            pending.remove(capability_type)
            ordered.append(views_by_type[capability_type])
    return ordered

journey_views = manifest_ordered_views(journey_entries, journey_views_by_type)
journey_cases = []
for view in journey_views:
    name, fields = view_details(view)
    callback_field = next((kind for field, kind in fields if field == "callback"), None)
    if callback_field:
        callback_type = callback_field
    elif name == "IdpCallbackView":
        model_match = re.search(r"final class IdpCallbackViewModel[\s\S]*?    let callback:\s*(\w+)", view.read_text())
        if not model_match:
            raise RuntimeError(f"No callback declaration in {view}")
        callback_type = model_match.group(1)
    else:
        raise RuntimeError(f"No callback initializer field in {view}")
    binding = lower_camel(callback_type)
    journey_cases.append(f"        case let {binding} as {callback_type}:\n            {invocation(view, binding)}")

if "HiddenValueCallback" in {entry["type"] for entry in manifest_entries["journey"]}:
    journey_cases.append("        case _ as HiddenValueCallback:\n            EmptyView()")

journey_dispatcher = work / "TemplateSources/JourneyFlow/ContinueNodeView.swift"
text = journey_dispatcher.read_text()
journey_imports = sorted({imported for entry in journey_entries for imported in entry["imports"]} - {"PingJourney", "PingJourneyPlugin"})
text = text.replace("// PLACEHOLDER_TIER_IMPORTS", "\n".join(f"import {imported}" for imported in journey_imports))
text = text.replace("// PLACEHOLDER_CALLBACK_CASES", "\n".join(journey_cases))
journey_types = [entry["type"] for entry in journey_entries if entry["selfAdvancing"]]
text = text.replace("// PLACEHOLDER_SELF_ADVANCING_TYPES", "\n            ".join(f"callback is {name} ||" for name in journey_types))
selected_journey_types = set(journey_views_by_type)
fido_check = "callback is FidoRegistrationCallback || callback is FidoAuthenticationCallback" if "FidoAuthenticationCallback" in selected_journey_types else "false"
conditional_check = "node.callbacks.contains { callback in\n            (callback as? FidoAuthenticationCallback)?.isConditionalMediationRequested == true\n        }" if "FidoAuthenticationCallback" in selected_journey_types else "false"
text = text.replace("// PLACEHOLDER_FIDO_FALLBACK_CHECK\n            false", fido_check)
text = text.replace("// PLACEHOLDER_CONDITIONAL_MEDIATION_CHECK\n        false", conditional_check)
journey_dispatcher.write_text(text)

davinci_views = sorted((work / "TemplateSources/DaVinciFlow").glob("*View.swift"))
davinci_by_type = {}
for view in davinci_views:
    if view.name in {"AuthenticatedView.swift", "ContentView.swift", "LoginView.swift"}:
        continue
    name, fields = view_details(view)
    field_info = next(((field, kind) for field, kind in fields if field in ("field", "collector")), None)
    if field_info:
        davinci_by_type.setdefault(field_info[1], []).append(view)

davinci_cases = []
for collector_type, views in davinci_by_type.items():
    binding = lower_camel(collector_type)
    lines = [f"        case let {binding} as {collector_type}:"]
    if len(views) == 1:
        call = invocation(views[0], binding, boolean_on_next=True)
        lines.append(f"            {call}")
    else:
        preferred = "MultiSelectComboBoxView.swift" if collector_type == "MultiSelectCollector" else "SingleSelectDropdownView.swift"
        alternate = "MultiSelectCheckBoxView.swift" if collector_type == "MultiSelectCollector" else "SingleSelectRadioView.swift"
        expected_type = "COMBOBOX" if collector_type == "MultiSelectCollector" else "DROPDOWN"
        by_name = {view.name: view for view in views}
        lines.extend([
            f'            if {binding}.type == "{expected_type}" {{',
            f"                {invocation(by_name[preferred], binding, boolean_on_next=True)}",
            "            } else {",
            f"                {invocation(by_name[alternate], binding, boolean_on_next=True)}",
            "            }",
        ])
    davinci_cases.append("\n".join(lines))

davinci_dispatcher = work / "TemplateSources/DaVinciFlow/CollectorNodeView.swift"
text = davinci_dispatcher.read_text()
davinci_entries = [entry for entry in manifest_entries["davinci"] if entry["type"] in davinci_by_type]
davinci_imports = sorted({imported for entry in davinci_entries for imported in entry["imports"]} - {"PingDavinci", "PingDavinciPlugin"})
text = text.replace("// PLACEHOLDER_TIER_IMPORTS", "\n".join(f"import {imported}" for imported in davinci_imports))
text = text.replace("// PLACEHOLDER_COLLECTOR_CASES", "\n".join(davinci_cases))
davinci_types = [entry["type"] for entry in davinci_entries if entry["selfAdvancing"]]
text = text.replace("// PLACEHOLDER_SELF_ADVANCING_TYPES", "\n            ".join(f"collector is {name} ||" for name in davinci_types))
davinci_dispatcher.write_text(text)

for source in (work / "TemplateSources").rglob("*.swift"):
    text = source.read_text()
    leftovers = sorted(set(re.findall(r"PLACEHOLDER_[A-Z_]+", text)))
    if leftovers:
        raise RuntimeError(f"Unsubstituted placeholders in {source}: {', '.join(leftovers)}")

package_lines = [
    "// swift-tools-version: 6.0",
    "import PackageDescription",
    "",
    "let package = Package(",
    '    name: "PingTemplateCompile",',
    "    platforms: [.iOS(.v18)],",
    "    products: [",
]
package_lines.extend(f'        .library(name: "{name}", targets: ["{name}"]),' for name in products)
package_lines.extend([
    "    ],",
    '    dependencies: [',
    '        .package(url: "https://github.com/pingidentity/pingone-mobile-sdk-ios.git", exact: "2.3.1"),',
    '        .package(url: "https://github.com/google/GoogleSignIn-iOS.git", exact: "9.0.0"),',
    '        .package(url: "https://github.com/facebook/facebook-ios-sdk.git", "18.1.0"..<"19.0.0"),',
    '    ],',
    "    targets: [",
])
package_lines.extend("        " + definition.replace("\n", "\n        ") + "," for definition in definitions)
package_lines.extend([
    '        .target(name: "PingRecognize", dependencies: ["PingJourneyPlugin"], path: "RecognizeStandIn"),',
])
for flow, dependencies in flow_dependencies.items():
    dependency_text = ", ".join(f'"{name}"' for name in dependencies)
    package_lines.append(f'        .target(name: "{flow}", dependencies: [{dependency_text}], path: "TemplateSources/{flow}"),')
package_lines.extend(["    ]", ")", ""])
(work / "Package.swift").write_text("\n".join(package_lines))

print(f"Generated {len(journey_views)} Journey callback views and {sum(len(v) for v in davinci_by_type.values())} DaVinci collector views")
print(f"Scratch package: {work}")
PY
then
    exit 1
fi

status=0
for flow in OIDCFlow JourneyFlow DaVinciFlow; do
    log="$WORK_DIR/$flow-build.log"
    derived_data="$WORK_DIR/DerivedData/$flow"
    printf '\nBuilding %s for a generic iOS Simulator destination...\n' "$flow"
    if (cd "$WORK_DIR" && xcodebuild -scheme "$flow" -destination 'generic/platform=iOS Simulator' -configuration Debug -derivedDataPath "$derived_data" CODE_SIGNING_ALLOWED=NO build) >"$log" 2>&1; then
        printf '%s: BUILD SUCCEEDED\n' "$flow"
    else
        printf '%s: BUILD FAILED; diagnostic file is %s\n' "$flow" "$log" >&2
        if ! grep -E '(^|/)[^:]+\.swift:[0-9]+:[0-9]+: (error|warning):' "$log" >&2; then
            grep -i -C 3 'error:' "$log" >&2 || true
        fi
        status=1
    fi
done

printf '\nBuild logs and generated sources remain under %s\n' "$WORK_DIR"
exit "$status"
