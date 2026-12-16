#!/usr/bin/env bash

set -uo pipefail

usage() {
    printf 'Usage: %s [--skill <dir>] [--compile] [--generated <dir> --flow <journey|davinci> --tier <basic|standard|full>] [--exact-type <type>] [--select <addon-type>] [--recognize-gated]\n' "$0" >&2
    printf 'Requires PING_SDK_SRC to point at a ping-ios-sdk checkout of the sdkVersion in assets/sdk-capabilities.json.\n' >&2
}

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SKILL_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
RUN_COMPILE=0
GENERATED_DIR=""
GENERATION_FLOW=""
GENERATION_TIER=""
GENERATION_SELECTED=""
GENERATION_EXACT_TYPES=""
GENERATION_EXACT=0
RECOGNIZE_GATED=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skill)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            SKILL_DIR=$2
            shift 2
            ;;
        --compile)
            RUN_COMPILE=1
            shift
            ;;
        --generated)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            GENERATED_DIR=$2
            shift 2
            ;;
        --flow)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            GENERATION_FLOW=$2
            shift 2
            ;;
        --tier)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            GENERATION_TIER=$2
            shift 2
            ;;
        --select)
            [[ $# -ge 2 ]] || { usage; exit 2; }
            GENERATION_SELECTED+="$2"$'\n'
            shift 2
            ;;
        --exact-type)
            [[ $# -ge 2 && -n $2 ]] || { usage; exit 2; }
            GENERATION_EXACT=1
            GENERATION_EXACT_TYPES+="$2"$'\n'
            shift 2
            ;;
        --recognize-gated)
            RECOGNIZE_GATED=1
            shift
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
    printf '[sdk-source] PING_SDK_SRC must name a ping-ios-sdk checkout containing Package.swift.\n' >&2
    exit 2
fi
if [[ ! -f $SKILL_DIR/SKILL.md || ! -f $SKILL_DIR/README.md ]]; then
    printf '[skill-layout] %s is not an iOS skill directory with SKILL.md and README.md.\n' "$SKILL_DIR" >&2
    exit 2
fi

export SKILL_DIR PING_SDK_SRC GENERATED_DIR GENERATION_FLOW GENERATION_TIER GENERATION_SELECTED GENERATION_EXACT_TYPES GENERATION_EXACT RECOGNIZE_GATED

if [[ -n $GENERATED_DIR || -n $GENERATION_FLOW || -n $GENERATION_TIER || -n $GENERATION_SELECTED || $GENERATION_EXACT -eq 1 || $RECOGNIZE_GATED -eq 1 ]]; then
    if [[ -z $GENERATED_DIR || -z $GENERATION_FLOW || -z $GENERATION_TIER ]]; then
        printf '[generated-options] --generated, --flow, and --tier are required together for generated-variant checks.\n' >&2
        exit 2
    fi
    if [[ $GENERATION_FLOW != journey && $GENERATION_FLOW != davinci ]]; then
        printf '[generated-options] --flow must be journey or davinci.\n' >&2
        exit 2
    fi
    if [[ $GENERATION_TIER != basic && $GENERATION_TIER != standard && $GENERATION_TIER != full ]]; then
        printf '[generated-options] --tier must be basic, standard, or full.\n' >&2
        exit 2
    fi
fi
python3 -I - <<'PY'
from pathlib import Path, PurePosixPath
import json
import os
import plistlib
import re
import subprocess
import sys

skill = Path(os.environ["SKILL_DIR"]).resolve()
sdk = Path(os.environ["PING_SDK_SRC"]).resolve()
failures = []

def fail(check_id, message):
    failures.append((check_id, message))
    print(f"[{check_id}] {message}", file=sys.stderr)

# The capability manifest is the single source for the SDK version; every version check derives from it.
sdk_version = None
try:
    manifest_version = json.loads((skill / "assets/sdk-capabilities.json").read_text()).get("sdkVersion")
    if isinstance(manifest_version, str) and re.fullmatch(r"\d+\.\d+\.\d+", manifest_version):
        sdk_version = manifest_version
except (OSError, json.JSONDecodeError, AttributeError):
    pass
if sdk_version is None:
    fail("capability-manifest", "assets/sdk-capabilities.json must declare sdkVersion as MAJOR.MINOR.PATCH")
    sdk_version = "0.0.0"

# The checkout must be the release the skill targets: its newest changelog heading names that version.
changelog_path = sdk / "CHANGELOG.md"
changelog_heading = re.search(r"(?m)^## \[(\d+\.\d+\.\d+)[^\]]*\]", changelog_path.read_text()) if changelog_path.is_file() else None
if changelog_heading is None:
    fail("sdk-source", f"PING_SDK_SRC has no versioned CHANGELOG.md heading; point it at a {sdk_version} checkout")
elif changelog_heading.group(1) != sdk_version:
    fail("sdk-source", f"PING_SDK_SRC is at {changelog_heading.group(1)} but sdk-capabilities.json declares {sdk_version}")

skill_path = skill / "SKILL.md"
readme_path = skill / "README.md"
skill_text = skill_path.read_text()
readme_text = readme_path.read_text()
documentation_paths = sorted(set([skill_path, readme_path] + list(skill.glob("assets/**/*.md")) + list(skill.glob("references/**/*.md"))))
documentation = {path: path.read_text() for path in documentation_paths}
scannable_paths = documentation_paths + sorted(skill.glob("assets/**/*.template"))
scannable = {path: path.read_text() for path in scannable_paths}

frontmatter_match = re.match(r"\A---\n(.*?)\n---(?:\n|$)", skill_text, re.S)
frontmatter_data = {}
if not frontmatter_match:
    fail("skill-frontmatter", "SKILL.md has no parseable YAML frontmatter block")
else:
    parsed_frontmatter = subprocess.run(
        [
            "ruby", "-ryaml", "-rjson", "-e",
            "data = YAML.safe_load(ARGV[0], permitted_classes: [], aliases: false); puts JSON.generate(data)",
            frontmatter_match.group(1),
        ],
        text=True,
        capture_output=True,
        check=False,
    )
    if parsed_frontmatter.returncode != 0:
        fail("skill-frontmatter", f"YAML frontmatter could not be parsed: {parsed_frontmatter.stderr.strip()}")
    else:
        try:
            decoded = json.loads(parsed_frontmatter.stdout)
            if isinstance(decoded, dict):
                frontmatter_data = decoded
            else:
                fail("skill-frontmatter", "SKILL.md frontmatter must be a YAML mapping")
        except json.JSONDecodeError as error:
            fail("skill-frontmatter", f"YAML frontmatter could not be decoded: {error}")

description = frontmatter_data.get("description")
if not isinstance(description, str) or not description.strip():
    fail("skill-frontmatter", "description must be a non-empty YAML string")
elif len(description) > 1024:
    fail("skill-frontmatter", f"description is {len(description)} characters; maximum is 1,024")

compatibility = frontmatter_data.get("compatibility")
if not isinstance(compatibility, str) or not compatibility.strip():
    fail("skill-frontmatter", "compatibility must be a non-empty YAML string, not a mapping, list, or null")

metadata = frontmatter_data.get("metadata")
version = metadata.get("version") if isinstance(metadata, dict) else None
if str(version) != "1.1.0":
    fail("skill-frontmatter", "metadata.version must be 1.1.0")

line_count = len(skill_text.splitlines())
if line_count > 480:
    fail("skill-line-limit", f"SKILL.md has {line_count} lines; maximum is 480")

if f'.package(url: "https://github.com/ForgeRock/ping-ios-sdk", from: "{sdk_version}")' not in skill_text:
    fail("package-distribution", f"SDK package must use the ForgeRock URL with from: \"{sdk_version}\"")
scaffolding = skill / "assets/project-scaffolding.md"
if not scaffolding.is_file() or f"upToNextMajorVersion >= {sdk_version}" not in scaffolding.read_text():
    fail("package-distribution", f"scaffolding must use upToNextMajorVersion >= {sdk_version}")
scaffolding_text = scaffolding.read_text() if scaffolding.is_file() else ""
for needle in (
    "module InfoPlist", "INFOPLIST_FILE", "'CFBundleURLName' => 'google'", "'CFBundleURLName' => 'facebook'",
    "plutil -extract CFBundleURLTypes",
):
    if needle not in scaffolding_text:
        fail("info-plist-contract", f"project-scaffolding.md must keep the supplemental Info plist contract: missing {needle}")
unsupported_info_keys = re.compile(r"INFOPLIST_KEY_(?:CFBundleURLTypes|GID|Facebook|LSApplicationQueriesSchemes)")
for path, text in documentation.items():
    for block in re.findall(r"```[^\n]*\n(.*?)```", text, re.S):
        if unsupported_info_keys.search(block):
            fail("info-plist-keys", f"{path.relative_to(skill)} sets an INFOPLIST_KEY_* build setting that never reaches the built Info.plist; use the supplemental plist")
for path, text in documentation.items():
    for number, line in enumerate(text.splitlines(), 1):
        if re.search(r"(?m)^\s*pod\s+", line) or re.search(r"\bPodfile\b", line):
            fail("package-distribution", f"CocoaPods instruction remains at {path.relative_to(skill)}:{number}")

for path, text in scannable.items():
    if "SingleCheckboxCollector" in text:
        fail("davinci-collector-contract", f"SingleCheckboxCollector appears in {path.relative_to(skill)}; use BooleanCollector")

package_text = (sdk / "Package.swift").read_text()
products_match = re.search(r"var products: \[Product\] = \[(.*?)\n\]", package_text, re.S)
if not products_match:
    fail("module-map", "Cannot read unconditional products from SDK Package.swift")
    expected_products = []
else:
    expected_products = re.findall(r'\.library\(name: "([^"]+)"', products_match.group(1))
    expected_products.append("PingRecognize")

module_match = re.search(r"(?ms)^## Module Map\s*(.*?)(?=^##\s)", skill_text)
if not module_match:
    fail("module-map", "SKILL.md has no Module Map section")
    module_rows = []
else:
    module_rows = re.findall(r"(?m)^\|\s*`([^`]+)`\s*\|\s*`import\s+([^`]+)`\s*\|", module_match.group(1))
module_products = [product for product, imported in module_rows]
wrong_imports = [f"{product} imports {imported}" for product, imported in module_rows if product != imported]
missing = sorted(set(expected_products) - set(module_products))
extra = sorted(set(module_products) - set(expected_products))
if missing or extra or wrong_imports or len(module_products) != len(set(module_products)):
    details = []
    if missing:
        details.append("missing=" + ",".join(missing))
    if extra:
        details.append("unexpected=" + ",".join(extra))
    if wrong_imports:
        details.append("wrong imports=" + ",".join(wrong_imports))
    if len(module_products) != len(set(module_products)):
        details.append("duplicate rows")
    fail("module-map", f"Module Map differs from SDK products: {'; '.join(details)}")

capability_data = None
capability_path = skill / "assets/sdk-capabilities.json"
tiers = {"basic": 0, "standard": 1, "full": 2}
if not capability_path.is_file():
    fail("capability-manifest", "Capability manifest assets/sdk-capabilities.json is missing")
else:
    try:
        capability_data = json.loads(capability_path.read_text())
    except (OSError, json.JSONDecodeError) as error:
        fail("capability-manifest", f"Capability manifest cannot be parsed: {error}")

if capability_path.is_file() and unsupported_info_keys.search(capability_path.read_text()):
    fail("info-plist-keys", "sdk-capabilities.json names an INFOPLIST_KEY_* build setting that never reaches the built Info.plist; require Info.plist:<Key> instead")

capabilities_by_flow = {}
new_davinci_collectors = {
    "BooleanCollector", "PollingCollector", "QRCodeCollector", "ReadOnlyTextCollector",
    "ImageCollector", "MetadataCollector", "MobilePairingCollector",
}
if capability_data is not None:
    if not isinstance(capability_data, dict):
        fail("capability-manifest", "Capability manifest must be a JSON object")
    flows = capability_data.get("flows") if isinstance(capability_data, dict) else None
    if not isinstance(flows, dict) or set(flows) != {"journey", "davinci"}:
        fail("capability-manifest", "Capability manifest flows must contain exactly journey and davinci")
        flows = {}
    mapped_templates = set()
    for flow in ("journey", "davinci"):
        entries = flows.get(flow, [])
        if not isinstance(entries, list):
            fail("capability-manifest", f"Capability manifest flow {flow} must be an array")
            continue
        seen_types = set()
        valid_entries = []
        for entry in entries:
            if not isinstance(entry, dict):
                fail("capability-manifest", f"{flow} contains a non-object capability")
                continue
            capability_type = entry.get("type")
            if not isinstance(capability_type, str) or not re.fullmatch(r"[A-Za-z_]\w*", capability_type):
                fail("capability-manifest", f"{flow} contains an invalid capability type {capability_type!r}")
                continue
            if capability_type in seen_types:
                fail("capability-manifest", f"{flow} contains duplicate capability type {capability_type}")
            seen_types.add(capability_type)
            valid_entries.append(entry)
            if entry.get("minimumTier") not in {*tiers, "addon"}:
                fail("capability-manifest", f"{capability_type} has invalid minimumTier {entry.get('minimumTier')!r}")
            template = entry.get("template")
            if template is not None and not isinstance(template, str):
                fail("capability-manifest", f"{capability_type} template must be a relative string or null")
                template = None
            entry["template"] = template
            for field in ("imports", "products"):
                values = entry.get(field)
                if not isinstance(values, list) or not all(isinstance(value, str) and value for value in values):
                    fail("capability-manifest", f"{capability_type} {field} must be an array of non-empty strings")
                    values = []
                for value in values:
                    if value not in module_products:
                        fail("capability-manifest", f"{capability_type} names unknown SDK product/import {value}")
                entry[field] = values
            if not isinstance(entry.get("selfAdvancing"), bool):
                fail("capability-manifest", f"{capability_type} selfAdvancing must be Boolean")
            dispatch_before = entry.get("dispatchBefore", [])
            if not isinstance(dispatch_before, list) or not all(isinstance(value, str) and value for value in dispatch_before):
                fail("dispatcher-priority", f"{capability_type} dispatchBefore must be an array of capability types")
                dispatch_before = []
            entry["dispatchBefore"] = dispatch_before
            support_templates = entry.get("supportTemplates", [])
            if not isinstance(support_templates, list) or not all(isinstance(value, str) and value for value in support_templates):
                fail("capability-manifest", f"{capability_type} supportTemplates must be an array of relative strings")
                support_templates = []
            entry["supportTemplates"] = support_templates
            requirements = entry.get("requires", [])
            if not isinstance(requirements, list) or not all(isinstance(value, str) and value for value in requirements):
                fail("capability-manifest", f"{capability_type} requires must be an array of non-empty strings")
                requirements = []
            entry["requires"] = requirements
            for raw_template in [template, *support_templates]:
                if raw_template is None:
                    continue
                template_path = PurePosixPath(raw_template)
                if template_path.is_absolute() or ".." in template_path.parts:
                    fail("capability-manifest", f"{capability_type} template path is not repository-relative: {raw_template}")
                    continue
                mapped_templates.add(raw_template)
                if not (skill / raw_template).is_file():
                    fail("capability-manifest", f"{capability_type} names missing template {raw_template}")
        capabilities_by_flow[flow] = valid_entries
    for flow, folder in (("journey", "callbacks"), ("davinci", "collectors")):
        actual_templates = {str(path.relative_to(skill)) for path in (skill / "assets" / folder).glob("*.template")}
        unmapped = sorted(actual_templates - mapped_templates)
        if unmapped:
            fail("capability-manifest", f"Unmapped {flow} templates: {', '.join(unmapped)}")

    davinci_entries = {entry["type"]: entry for entry in capabilities_by_flow.get("davinci", [])}
    missing_collectors = sorted(new_davinci_collectors - set(davinci_entries))
    if missing_collectors:
        fail("davinci-collector-contract", f"Missing DaVinci manifest entries: {', '.join(missing_collectors)}")
    for capability_type in sorted(new_davinci_collectors & set(davinci_entries)):
        entry = davinci_entries[capability_type]
        if not entry.get("template"):
            fail("davinci-collector-contract", f"{capability_type} has no collector template")
        if capability_type == "MobilePairingCollector" and entry.get("requires") != ["PingOneMFA"]:
            fail("mobile-pairing-requirement", "MobilePairingCollector must require PingOneMFA")
    collector_reference = skill / "references/davinci-collectors.md"
    if not collector_reference.is_file() or not re.search(r"BooleanCollector[\s\S]{0,400}BOOLEAN", collector_reference.read_text()):
        fail("davinci-collector-contract", "DaVinci collector reference must document BooleanCollector inputType BOOLEAN")

# Validate a fully generated Swift package against tier closure or an exact type set.
generated_dir = os.environ.get("GENERATED_DIR", "")
if generated_dir and capabilities_by_flow:
    generated = Path(generated_dir).resolve()
    flow = os.environ.get("GENERATION_FLOW", "")
    tier = os.environ.get("GENERATION_TIER", "")
    selected_addons = {value for value in os.environ.get("GENERATION_SELECTED", "").splitlines() if value}
    exact_mode = os.environ.get("GENERATION_EXACT", "0") == "1"
    requested_types = [value for value in os.environ.get("GENERATION_EXACT_TYPES", "").splitlines() if value]
    recognize_gated = os.environ.get("RECOGNIZE_GATED", "0") == "1"
    all_entries = capabilities_by_flow.get(flow, [])
    by_type = {entry["type"]: entry for entry in all_entries}
    selected_by_type = {}

    def select_entry(entry):
        if entry.get("minimumTier") == "addon" and not recognize_gated:
            return
        selected_by_type[entry["type"]] = entry

    for selected_type in sorted(selected_addons):
        selected_entry = by_type.get(selected_type)
        if selected_entry is None or selected_entry.get("minimumTier") != "addon":
            fail("capability-manifest", f"--select {selected_type} is not an add-on capability for {flow}")
    if exact_mode:
        for requested_type in requested_types:
            if flow == "journey" and requested_type == "PingOneRecognizeCallback":
                if recognize_gated:
                    select_entry(by_type["PingOneRecognizeEnrollCallback"])
                    select_entry(by_type["PingOneRecognizeAuthenticateCallback"])
                continue
            if flow == "journey" and requested_type in {"PingOneRecognizeEnrollCallback", "PingOneRecognizeAuthenticateCallback"}:
                if recognize_gated:
                    select_entry(by_type[requested_type])
                continue
            selected_entry = by_type.get(requested_type)
            if selected_entry is None:
                fail("capability-manifest", f"Exact {flow} callback type {requested_type} has no capability manifest entry")
            else:
                select_entry(selected_entry)
    else:
        for entry in all_entries:
            if entry.get("minimumTier") in tiers and tiers[entry["minimumTier"]] <= tiers[tier]:
                select_entry(entry)
    if recognize_gated:
        for selected_type in sorted(selected_addons):
            selected_entry = by_type.get(selected_type)
            if selected_entry is not None and selected_entry.get("minimumTier") == "addon":
                select_entry(selected_entry)
    selected = list(selected_by_type.values())
    selected_types = set(selected_by_type)

    def dispatcher_case_pattern(capability_type):
        return rf"\bcase\s+(?:let\s+\w+\s+as|_\s+as|is)\s+(?:[A-Za-z_]\w*\.)?{re.escape(capability_type)}\b"
    package_path = generated / "Package.swift"
    xcode_project_paths = sorted(generated.glob("*.xcodeproj/project.pbxproj"))
    dependency_paths = ([package_path] if package_path.is_file() else []) + xcode_project_paths
    if not dependency_paths:
        fail("capability-manifest", f"Generated variant has no Package.swift or .xcodeproj/project.pbxproj under {generated}")
        package_text = ""
        dependency_label = "dependency manifest"
    else:
        package_text = "\n".join(path.read_text() for path in dependency_paths)
        dependency_label = "Package.swift/project.pbxproj"
    source_paths = sorted(generated.rglob("*.swift"))
    sources = {path.name: path for path in source_paths}

    def strip_generated_comments(text, hash_comments=False, xml_comments=False):
        output = []
        index = 0
        quote = None
        while index < len(text):
            if quote is not None:
                if text[index] == "\\" and index + 1 < len(text):
                    output.append(text[index:index + 2])
                    index += 2
                    continue
                if text.startswith(quote, index):
                    output.append(quote)
                    index += len(quote)
                    quote = None
                    continue
                output.append(text[index])
                index += 1
                continue
            if text.startswith('"""', index):
                quote = '"""'
                output.append(quote)
                index += len(quote)
                continue
            if text[index] == '"':
                quote = '"'
                output.append(text[index])
                index += 1
                continue
            if text.startswith("/*", index):
                end = text.find("*/", index + 2)
                end = len(text) if end == -1 else end + 2
                output.append("\n" * text[index:end].count("\n"))
                index = end
                continue
            if text.startswith("//", index) and (index == 0 or text[index - 1] != ":"):
                end = text.find("\n", index + 2)
                index = len(text) if end == -1 else end
                continue
            line_start = text.rfind("\n", 0, index) + 1
            if hash_comments and text[index] == "#" and not text[line_start:index].strip():
                end = text.find("\n", index + 1)
                index = len(text) if end == -1 else end
                continue
            if xml_comments and text.startswith("<!--", index):
                end = text.find("-->", index + 4)
                end = len(text) if end == -1 else end + 3
                output.append("\n" * text[index:end].count("\n"))
                index = end
                continue
            output.append(text[index])
            index += 1
        return "".join(output)

    live_sources = {name: strip_generated_comments(path.read_text()) for name, path in sources.items()}
    dispatcher_name = "ContinueNodeView.swift" if flow == "journey" else "CollectorNodeView.swift"
    dispatcher_path = sources.get(dispatcher_name)
    if dispatcher_path is None:
        fail("capability-manifest", f"Generated {flow} variant has no {dispatcher_name}")
        dispatcher_text = ""
    else:
        dispatcher_text = live_sources[dispatcher_name]
    if not re.search(r"\.id\(ObjectIdentifier\(", dispatcher_text):
        fail("view-identity", f"Generated {flow}/{tier} dispatcher must reset child @State with ObjectIdentifier view identity")
    for entry in selected:
        for referenced_type in entry.get("dispatchBefore", []):
            if referenced_type not in by_type:
                fail("dispatcher-priority", f"{entry['type']} names unknown dispatchBefore capability {referenced_type}")
    requirement_paths = [
        path for path in generated.rglob("*")
        if path.is_file() and path.suffix in {".xcconfig", ".entitlements", ".plist", ".pbxproj"} and "DerivedData" not in path.parts
    ]
    setting_texts = []
    for path in requirement_paths:
        setting_texts.append(strip_generated_comments(path.read_text(), hash_comments=True, xml_comments=True))
    live_requirement_text = "\n".join([*live_sources.values(), *setting_texts])

    # Requirements named Info.plist:<Key> are read from the plist the target actually names through INFOPLIST_FILE.
    project_text = "\n".join(path.read_text() for path in requirement_paths if path.suffix == ".pbxproj")
    supplemental_info = {}
    for relative in sorted(set(re.findall(r'INFOPLIST_FILE\s*=\s*"?([^";\n]+?)"?\s*;', project_text))):
        plist_path = generated / relative
        if not plist_path.is_file():
            fail("info-plist-contract", f"Generated {flow}/{tier} INFOPLIST_FILE {relative} does not exist")
            continue
        try:
            loaded = plistlib.loads(plist_path.read_bytes())
        except Exception as error:
            fail("info-plist-contract", f"Generated {flow}/{tier} supplemental plist {relative} cannot be parsed: {error}")
            continue
        if isinstance(loaded, dict):
            supplemental_info.update(loaded)

    def info_plist_requirement_present(specification):
        key, _, role = specification.partition(":")
        value = supplemental_info.get(key)
        if key != "CFBundleURLTypes":
            return isinstance(value, str) and value.strip() != ""
        for item in value if isinstance(value, list) else []:
            if not isinstance(item, dict) or item.get("CFBundleURLName") != role:
                continue
            schemes = item.get("CFBundleURLSchemes")
            if not (isinstance(schemes, list) and len(schemes) == 1 and isinstance(schemes[0], str) and schemes[0].strip()):
                continue
            if role == "facebook":
                app_id = supplemental_info.get("FacebookAppID")
                return isinstance(app_id, str) and app_id != "" and schemes[0] == f"fb{app_id}"
            return True
        return False

    def requirement_present(requirement):
        if requirement.startswith("Info.plist:"):
            return info_plist_requirement_present(requirement[len("Info.plist:"):])
        if requirement.startswith("INFOPLIST_KEY_"):
            return re.search(rf"(?m)^\s*\"?{re.escape(requirement)}\"?\s*=", live_requirement_text) is not None
        if requirement == "OpenURLMonitor.shared.handleOpenURL":
            return re.search(r"OpenURLMonitor\s*\.\s*shared\s*\.\s*handleOpenURL\s*\(", live_requirement_text) is not None
        return requirement in live_requirement_text

    for entry in selected:
        capability_type = entry["type"]
        case_pattern = dispatcher_case_pattern(capability_type)
        if not re.search(case_pattern, dispatcher_text):
            fail("capability-manifest", f"Generated {flow}/{tier} dispatcher has no case for {capability_type}")
        for later_type in entry.get("dispatchBefore", []):
            if later_type not in selected_types:
                continue
            later_match = re.search(dispatcher_case_pattern(later_type), dispatcher_text)
            current_match = re.search(case_pattern, dispatcher_text)
            if later_match is None:
                fail("dispatcher-priority", f"Generated {flow}/{tier} dispatcher lacks {later_type}, required after {capability_type}")
            elif current_match is not None and current_match.start() > later_match.start():
                fail("dispatcher-priority", f"Generated {flow}/{tier} dispatcher puts superclass {later_type} before required subclass {capability_type}")
        templates = [entry.get("template"), *entry.get("supportTemplates", [])]
        for raw_template in templates:
            if raw_template is None:
                continue
            filename = PurePosixPath(raw_template).name.removesuffix(".template")
            if filename not in sources:
                fail("capability-manifest", f"Generated {flow}/{tier} is missing {capability_type} template {filename}")
        for imported in entry.get("imports", []):
            if not re.search(rf"(?m)^import\s+{re.escape(imported)}\s*$", dispatcher_text):
                fail("capability-manifest", f"Generated {flow}/{tier} dispatcher lacks import {imported} for {capability_type}")
        for product in entry.get("products", []):
            product_present = f'"{product}"' in package_text or re.search(rf'(?m)\bproductName\s*=\s*"?{re.escape(product)}"?\s*;', package_text)
            if not product_present:
                fail("capability-manifest", f"Generated {flow}/{tier} {dependency_label} lacks {product} for {capability_type}")
        for requirement in entry.get("requires", []):
            if not requirement_present(requirement):
                fail("capability-manifest", f"Generated {flow}/{tier} lacks live requirement {requirement} for {capability_type}")
    required_imports = {
        "journey": {"PingJourney", "PingJourneyPlugin", "PingOidc", "PingOrchestrate", "PingLogger", "PingStorage"},
        "davinci": {"PingDavinci", "PingDavinciPlugin", "PingOidc", "PingOrchestrate", "PingLogger", "PingStorage"},
    }
    selected_imports = required_imports[flow] | {imported for entry in selected for imported in entry.get("imports", [])}
    selected_products = required_imports[flow] | {product for entry in selected for product in entry.get("products", [])}
    selected_template_names = {
        PurePosixPath(raw).name.removesuffix(".template")
        for entry in selected
        for raw in [entry.get("template"), *entry.get("supportTemplates", [])]
        if raw is not None
    }
    subject = "callback" if flow == "journey" else "collector"
    live_source_text = "\n".join(live_sources.values())
    for entry in all_entries:
        capability_type = entry["type"]
        if capability_type in selected_types:
            continue
        category = "add-on" if entry.get("minimumTier") == "addon" else "capability"
        if re.search(dispatcher_case_pattern(capability_type), dispatcher_text):
            fail("capability-manifest", f"Generated {flow}/{tier} contains unselected {category} case {capability_type}")
        for raw_template in [entry.get("template"), *entry.get("supportTemplates", [])]:
            if raw_template is None:
                continue
            filename = PurePosixPath(raw_template).name.removesuffix(".template")
            if filename in sources and filename not in selected_template_names:
                fail("capability-manifest", f"Generated {flow}/{tier} contains unselected {category} template {filename}")
        for imported in set(entry.get("imports", [])) - selected_imports:
            import_pattern = rf"(?m)^\s*import\s+{re.escape(imported)}\s*$"
            for source_name, source_text in live_sources.items():
                if re.search(import_pattern, source_text):
                    fail("capability-manifest", f"Generated {flow}/{tier} contains unselected-only import {imported} in {source_name} for {capability_type}")
        for product in set(entry.get("products", [])) - selected_products:
            product_present = f'"{product}"' in package_text or re.search(rf'(?m)\bproductName\s*=\s*"?{re.escape(product)}"?\s*;', package_text)
            if product_present:
                fail("capability-manifest", f"Generated {flow}/{tier} contains unselected-only product {product} for {capability_type}")
        if entry.get("selfAdvancing") is True:
            self_advancing_pattern = rf"\b{subject}\s+is\s+(?:[A-Za-z_]\w*\.)?{re.escape(capability_type)}\b"
            if re.search(self_advancing_pattern, dispatcher_text):
                fail("capability-manifest", f"Generated {flow}/{tier} contains unselected self-advancing reference {capability_type}")
        if capability_type == "IdpCollector":
            if re.search(r"\bIdpCollector\b", live_source_text):
                fail("capability-manifest", f"Generated {flow}/{tier} contains an unselected IdpCollector reference")
            if re.search(r"OpenURLMonitor\s*\.\s*shared\s*\.\s*handleOpenURL\s*\(", live_source_text):
                fail("capability-manifest", f"Generated {flow}/{tier} contains unselected social URL handling")
    selection_mode = "exact" if exact_mode else "tier"
    selected_addon_types = sorted(entry["type"] for entry in selected if entry.get("minimumTier") == "addon")
    print(f"Generated-variant audit: {generated}, flow={flow}, tier={tier}, selection={selection_mode}, capabilities={len(selected)}, add-ons={','.join(selected_addon_types) or 'none'}, recognizeGated={str(recognize_gated).lower()}")

for path, text in documentation.items():
    if re.search(r"do(?:es)?\s+NOT\s+exist[\s\S]{0,400}`par`", text, re.I):
        fail("oidc-par-exists", f"Stale par-does-not-exist guidance remains in {path.relative_to(skill)}")

oidc_reference = skill / "references/oidc-web-reference.md"
if not oidc_reference.is_file() or not re.search(r"OidcError[\s\S]{0,900}configurationError", oidc_reference.read_text()):
    fail("oidc-contract", "OIDC reference must include configurationError in its OidcError cases")

reference_contract = {
    "references/oidc-web-reference.md": [
        f"SDK {sdk_version}", "typealias OidcWebClient = Workflow", "httpClient",
        ".configurationError(message:)", ".ephemeralAuthSession", ".nativeBrowserApp",
        "httpsCallbackUnsupportedOS", "invalidHTTPSRedirectConfiguration",
    ],
    "references/oidc-advanced.md": [
        "OidcDeviceClient", "DeviceFlowStatus", "case .started", "case .polling",
        "case .success", "case .expired", "case .accessDenied", "case .failure",
        "authorize(verificationUriComplete:)", "config.par = true", "AuthorizationDetail",
        ".double(", "createOidcWebClient(json:)", "openId", "tokenEndpoint",
        "OAuthAuthorizationError", "extractOAuthError(from:)", "buildAuthorizeParams",
    ],
}
for relative_path, required_terms in reference_contract.items():
    path = skill / relative_path
    if not path.is_file():
        fail("oidc-contract", f"Missing required OIDC reference {relative_path}")
        continue
    text = path.read_text()
    for term in required_terms:
        if term not in text:
            fail("oidc-contract", f"{relative_path} lacks required OIDC contract term {term}")

redirect_contract = {
    "SKILL.md": ["webcredentials", "applinks", "OpenURLMonitor", "references/oidc-advanced.md"],
    "assets/AppOidc.swift.template": ["PLACEHOLDER_OIDC_BROWSER_TYPE"],
    "assets/App.swift.oidc.template": [
        "PLACEHOLDER_OIDC_URL_HANDLING_BEGIN", "PLACEHOLDER_OIDC_URL_HANDLING_END",
        "PLACEHOLDER_OIDC_NATIVE_ACTIVATION_BEGIN", "PLACEHOLDER_OIDC_NATIVE_ACTIVATION_END",
    ],
    "assets/project-scaffolding.md": [
        "webcredentials:", "applinks:", "iOS 17.4", "macOS 14.4", "scheme only",
    ],
}
for relative_path, required_terms in redirect_contract.items():
    text = (skill / relative_path).read_text()
    for term in required_terms:
        if term not in text:
            fail("oidc-contract", f"{relative_path} lacks redirect contract term {term}")
if "`redirectUri` must use a custom scheme" in skill_text:
    fail("oidc-contract", "Wizard still rejects HTTPS redirect URIs")

path_pattern = re.compile(r"(?:assets|references)/[A-Za-z0-9_./{}*,?-]+")
for document in (skill_path, readme_path):
    for match in path_pattern.finditer(document.read_text()):
        raw_path = match.group(0)
        candidates = [raw_path]
        brace = re.search(r"\{([^{}]+)\}", raw_path)
        if brace:
            candidates = [raw_path[:brace.start()] + value + raw_path[brace.end():] for value in brace.group(1).split(",")]
        for candidate in candidates:
            candidate_paths = sorted(skill.glob(candidate)) if any(char in candidate for char in "*?") else [skill / candidate]
            if not candidate_paths or not all(path.exists() for path in candidate_paths):
                fail("skill-reference-path", f"Missing path {candidate} referenced by {document.name}")

# Source-backed prerequisites for task-specific authentication and device products.
module_sections = {
    "references/mfa-and-migration.md": [
        "AuthMigration.start", "PingOneMFA.initialize", "OathClient.createClient",
        "PushClient.createClient", "MigrationProgress", "cleanupLegacyData = false",
        "getDeviceInfo", "processRemoteNotification", "notificationExpired",
        "FacebookLimitedLoginConfigurable", "pushNumberChallengeError",
    ],
    "references/device-management.md": [
        "DeviceClientConfig", "DefaultDeviceIdentifier", "TamperDetector.analyze",
        "DeviceIdentifierConfiguration", "forceRunOnSimulator", "NSLocationWhenInUseUsageDescription",
    ],
    "references/recognize.md": [
        "PingOneRecognizeEnrollCallback", "PingOneRecognizeAuthenticateCallback",
        "RecognizeError", "SharedErrorCode", "--global",
    ],
}
for relative, entries in module_sections.items():
    path = skill / relative
    if not path.is_file():
        fail("module-reference-missing", f"{relative} is required")
        continue
    document = path.read_text()
    for entry in entries:
        if entry not in document:
            fail("module-reference-contract", f"{relative} must explain {entry}")

# Keep advanced FIDO and device-approval guidance in sync with the supported APIs.
fido_reference = skill / "references/fido-advanced.md"
if not fido_reference.is_file():
    fail("fido-reference-missing", "references/fido-advanced.md is required")
else:
    fido_text = fido_reference.read_text()
    required_fido_text = [
        "authenticateWithAutoFill", "FidoUserIDEncoding", "FidoError.canceled",
        "isConditionalMediationRequested", "isManualButtonEnabled",
        "preferImmediatelyAvailableCredentials", "allowCredentials", "excludeCredentials",
        "DeviceBindingConfig.logger", "backchannelUri", "status 400",
    ]
    for required_text in required_fido_text:
        if required_text not in fido_text:
            fail("fido-reference-contract", f"references/fido-advanced.md is missing {required_text}")
    if re.search(r"DaVinci[^\n]*(?:supports|provides)[^\n]*authenticateWithAutoFill", fido_text):
        fail("fido-reference-contract", "Do not claim DaVinci has an autofill method")
suspended_template = skill / "assets/callbacks/SuspendedTextOutputCallbackView.swift.template"
if not suspended_template.is_file():
    fail("suspended-template-missing", "The SuspendedTextOutputCallback template is required")

# A resume link can cold-start the app before any ContinueNode exists, so resume must not depend on node state.
journey_content_template = skill / "assets/ContentView.swift.journey.template"
journey_login_template = skill / "assets/LoginView.swift.journey.template"
if journey_content_template.is_file() and journey_login_template.is_file():
    journey_content_text = journey_content_template.read_text()
    journey_login_text = journey_login_template.read_text()
    login_view_uses = len(re.findall(r"\bLoginView\(", journey_content_text))
    resume_url_arguments = len(re.findall(r"resumeURL:\s*resumeURL", journey_content_text))
    if login_view_uses == 0 or login_view_uses != resume_url_arguments:
        fail("journey-resume-wiring", "Every LoginView in ContentView.swift.journey.template must receive resumeURL so a link arriving before a ContinueNode can resume")
    if not re.search(r"else if let resumeURL\b", journey_login_text):
        fail("journey-resume-wiring", "LoginView.swift.journey.template must offer an explicit resume action when no ContinueNode exists")

# Continue submits the node with whatever outcome the SDK wrote, so offer it only after an SDK-returned failure.
for fido_view in ("FidoAuthenticationCallbackView", "FidoRegistrationCallbackView"):
    fido_template = skill / f"assets/callbacks/{fido_view}.swift.template"
    if not fido_template.is_file():
        continue
    fido_view_text = fido_template.read_text()
    continue_buttons = len(re.findall(r'Button\("Continue"', fido_view_text))
    gated_buttons = len(re.findall(r'if failureRecorded\s*\{\s*Button\("Continue"', fido_view_text))
    if continue_buttons == 0 or continue_buttons != gated_buttons:
        fail("fido-continue-gating", f"{fido_view} must offer Continue only inside `if failureRecorded`, set only for failures the SDK returned")

sdk_symbols = """
Node ContinueNode SuccessNode FailureNode ErrorNode Session Workflow Callback Collector
Journey DaVinci OidcWebClient OidcWebClientConfig OidcClient OidcClientConfig OidcOptions OidcError OidcModule
OidcDeviceClient DeviceFlowStatus DeviceAuthorizationResponse AuthorizationDetail AuthorizationDetailValue
OAuthAuthorizationError OpenIdConfiguration JsonConfigError Pkce HttpClientProtocol BrowserError
User Token UserInfo StorageDelegate KeychainStorage SecuredKeyEncryptor
Logger LogManager BrowserType BrowserMode BrowserLauncher OpenURLMonitor
NameCallback PasswordCallback TextInputCallback ChoiceCallback TextOutputCallback
ValidatedUsernameCallback ValidatedPasswordCallback StringAttributeInputCallback
NumberAttributeInputCallback BooleanAttributeInputCallback ConfirmationCallback
TermsAndConditionsCallback KbaCreateCallback ConsentMappingCallback PollingWaitCallback
SelectIdpCallback IdpCallback HiddenValueCallback SuspendedTextOutputCallback
FidoRegistrationCallback FidoAuthenticationCallback DeviceProfileCallback
DeviceBindingCallback DeviceSigningVerifierCallback ReCaptchaEnterpriseCallback
TextCollector PasswordCollector SubmitCollector LabelCollector FlowCollector
MultiSelectCollector SingleSelectCollector PhoneNumberCollector ProtectCollector
FidoRegistrationCollector FidoAuthenticationCollector DeviceRegistrationCollector
DeviceAuthenticationCollector IdpCollector ValidatedCollector
BooleanCollector BooleanCollectorAppearance PollingCollector PollingStatus PollingError QRCodeCollector
ReadOnlyTextCollector ImageCollector MetadataCollector MobilePairingCollector RichContent RichContentReplacement Geo
PingOneProtectInitializeCallback PingOneProtectEvaluationCallback
PingOneRecognizeEnrollCallback PingOneRecognizeAuthenticateCallback RecognizeError
RecognizeSuccess RecognizeEnrollConfig RecognizeAuthenticateConfig SharedErrorCode
JourneyAware ContinueNodeAware Closeable Submittable Option ValidationError FailedPolicy Device
createDaVinci createJourney createOidcWebClient createOidcDeviceClient daVinciUser journeyUser oidcLoginUser user signOff
userinfo revoke token authorize deviceAuthorization extractOAuthError extractCodeAndGetToken generateAuthorizeUrl
buildAuthorizeParams wireValue oidcInitialize logout start next module config
clientId scopes redirectUri discoveryEndpoint acrValues loginHint state nonce display prompt uiLocales
storage refreshThreshold additionalParameters serverUrl realm cookie timeout browserType browserMode
callbacks collectors header description footer submitButtonText
name password text selectedIndex choices message messageType username options accepted
selectedQuestion selectedAnswer value providers provider scripts validations validate
id label type required collect bind sign enroll authenticate register failedDescription handleOpenURL handleAppActivation
retrieveSelfie failedPolicies policies code sdkCode debuggingInfo
sdkUserCancelled coreFaceNotMatching sdkNoNetworkConnection coreUserLockedOut cameraPermissionDenied
forceAuth noSession resumeRequest currentBrowser isInProgress errorMessage errorCode
        FidoUserIDEncoding authenticateWithAutoFill isConditionalMediationRequested isManualButtonEnabled
        preferImmediatelyAvailableCredentials includeModelName canceled base64 backchannelUri resume
appearance richContent replacements href titleEnabled imageUrl hyperlinkUrl imageData fallbackText metadata setResult setError
checkbox close populateDevices
extensionLabel showExtension isAutomatic poll complete continue timedOut input initialize northAmerica switch
allowUserDefinedQuestions predefinedQuestions displayName fields content
createDate terms version waitTime pageDescription pageFooter pageHeader
countryCode phoneNumber devices title iconSrc isDefault uiConfig selfie idpType logger verify
openId httpClient par authorizationDetails tokenEndpoint userCode verificationUri verificationUriComplete
code errorUri started polling expired accessDenied double string bool object custom
https ephemeralAuthSession nativeBrowserApp httpsCallbackUnsupportedOS invalidHTTPSRedirectConfiguration generate
cause continueNode authSession sfViewController login standard information error warning type
apiError authorizeError networkError unknown configurationError
AuthMigration MigrationProgress MigrationStep AuthMigrationError BindingMigration
OathClient OathCredential OathConfiguration addCredentialFromUri generateCode createClient
PushClient PushConfiguration PushNotification PushType PushError approveNotification approveChallengeNotification
approveBiometricNotification processNotification setDeviceToken notificationExpired pushNumberChallengeError sentAt isExpired
MFAPushNotification PingOneMFA OtpCodeInfo PingOneMFADeviceInfo PingOneMFAError initialize pair getDeviceInfo getOneTimePasscode
processRemoteNotification processRemoteNotificationAction generateMobilePayload getNotificationCategories secondsRemaining
DeviceClient DeviceClientConfig DeviceRepository OathDevice PushDevice BoundDevice ProfileDevice WebAuthnDevice
DefaultDeviceIdentifier DeviceIdentifierConfiguration UUIDDeviceIdentifier keySize keychainAccount useEncryption
FacebookLimitedLoginConfigurable facebookLimitedLoginEnabled challenge default
accounts errors update analyze cleanupLegacyData noLegacyDataFound migrateIfNeeded isMigrationNeeded
inProgress stepCompleted dry australia canada europe singapore deviceName location oath
""".split()
for symbol in sdk_symbols:
    result = subprocess.run(
        ["grep", "-R", "-q", "-w", "--include=*.swift", symbol, str(sdk)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    if result.returncode != 0:
        fail("sdk-symbol", f"SDK symbol {symbol} was not found under PING_SDK_SRC")

# Audit every member read/call in current Swift templates and reference examples.
# A member must be in the maintained SDK inventory or have an exact non-SDK
# classification; this prevents a newly used SDK property from being overlooked.
example_sources = {path: path.read_text() for path in skill.glob("assets/**/*.template")}
for document in [skill_path, readme_path] + sorted(skill.glob("references/*.md")):
    document_text = document.read_text()
    swift_blocks = re.findall(r"```swift\s*\n(.*?)```", document_text, re.S)
    inline_code = re.findall(r"(?<!`)`([^`\n]+)`(?!`)", document_text)
    if swift_blocks or inline_code:
        example_sources[document] = "\n".join(swift_blocks + inline_code)

non_sdk_member_reasons = {
    "Application view models and capability metadata": set("dispatchBefore onResume resumeURL refresh".split()),
    "Swift standard library, Foundation, Result, and concurrency": set("""
        append cancel capitalized compactMap contains createDate current down each enumerated trimmingCharacters whitespacesAndNewlines queryItems URL
        filter first forEach indices insert isCancelled isEmpty isNumber joined keys map
        never none offset remove removeAll run self sleep sorted success failure tag unknown
        domain errorDomain rawValue
        data endIndex firstMatch link lowerBound lowercased prettyPrinted range scheme sortedKeys startIndex upperBound utf8
        """.split()),
    "SwiftUI, UIKit, Observation, and SF Symbol components": set("""
        active autocorrectionDisabled background badge black blue body bold bordered
        borderedProminent bottom bottomTrailing buttonStyle center circle circular clear
        color connectedScenes content cornerRadius decimalPad disabled down fill font
        fontWeight foregroundColor foregroundStyle frame gray green headline horizontal
        ignoresSafeArea caption infinity information isPressed keyboardType largeTitle leading
        lineLimit localizedDescription medium menu multilineTextAlignment navigationBarBackButtonHidden
        numberPad octagon onAppear onChange onDisappear onOpenURL onSubmit opacity orange
        overlay padding phonePad pickerStyle plain play primary progressViewStyle red
        regularMaterial resizable right scaleEffect scaledToFit scenePhase seal secondary
        segmented semibold sentences shadow shield slash square stroke subheadline system
        systemBackground systemGray6 tail task telephoneNumber textContentType
        textInputAutocapitalization tint title2 title3 toggle toggleStyle top topLeading
        triangle truncationMode underline vertical warning white windows
        accessibilityLabel empty failed interpolation roundedBorder textFieldStyle
        """.split()),
    "App-owned views, view models, and local example models": set("""
        authState authenticating callback completed countries cookieName davinci dialCode
        errorMessage hasCompleted hasStartedAuthorization idpCollector isLoading
        isLoadingUserInfo journey journeyName loadUserInfo node oidc oidcWebClient
        onNext onRefresh onStart performAuthorization pingRed pingRedDark pingTextField
        reset retry scenePhase shared signOut startVerification state userInfo userInfoError
        build collector lastContinueNode onRetry retryRecoverableTimeout shouldValidate timeoutRetryShouldRestart
        """.split()),
    "Explicitly documented nonexistent APIs": set("accept answer buttonDisplayName getData int question setProvider".split()),
    "Server-side Journey export JavaScript": set("_id get goTo putShared withCallbacks".split()),
    "File formats, registry configuration, Ruby DSL, and literal URL components": set("""
        GIDClientID GIDServerClientID bareRepository db en example file_ref github imageset json md mobile netrc newData objects package
        pbxproj ping plist product product_ref root_object sh swift swiftpm template txt
        well xcassets xcodeproj xcworkspace
        """.split()),
}
non_sdk_members = {member for members in non_sdk_member_reasons.values() for member in members}
sdk_member_set = set(sdk_symbols)
sdk_member_uses = {}
non_sdk_member_uses = {}
unclassified_members = {}
member_reference_count = 0
for path, source_text in sorted(example_sources.items(), key=lambda item: str(item[0])):
    source_text = re.sub(r"/\*.*?\*/", "", source_text, flags=re.S)
    source_text = re.sub(r"//[^\n]*", "", source_text)
    for member in re.findall(r"\.([A-Za-z_]\w*)", source_text):
        member_reference_count += 1
        relative = str(path.relative_to(skill))
        if member in sdk_member_set:
            sdk_member_uses.setdefault(member, set()).add(relative)
        elif member in non_sdk_members:
            non_sdk_member_uses.setdefault(member, set()).add(relative)
        else:
            unclassified_members.setdefault(member, set()).add(relative)
for member, paths in sorted(unclassified_members.items()):
    fail("sdk-symbol", f"Unclassified member reference .{member} in {', '.join(sorted(paths))}; add a verified SDK symbol or a narrow exclusion")
print(f"Member-reference audit: {member_reference_count} uses, {len(sdk_member_uses) + len(non_sdk_member_uses) + len(unclassified_members)} distinct; SDK={len(sdk_member_uses)}, excluded={len(non_sdk_member_uses)}, unclassified={len(unclassified_members)}")
if os.environ.get("PING_VALIDATOR_AUDIT") == "1":
    for reason, members in non_sdk_member_reasons.items():
        used = sorted(set(members) & set(non_sdk_member_uses))
        print(f"Exclusion ({reason}): {', '.join(used)}")
    print("SDK members used: " + ", ".join(sorted(sdk_member_uses)))

for path, text in scannable.items():
    for number, line in enumerate(text.splitlines(), 1):
        relative = path.relative_to(skill)
        if "swift package-registry set" in line and "--global" not in line:
            fail("registry-global-scope", f"Registry set command lacks --global at {relative}:{number}")
        if ".netrc" in line.lower() and not re.search(r"do not use|never|ignored|not recommend|only the keychain", line, re.I):
            fail("registry-netrc", f"Possible .netrc recommendation at {relative}:{number}")
        if "dl.cloudsmith.io/" in line:
            fail("registry-credential-url", f"Credential-bearing Cloudsmith URL form remains at {relative}:{number}")
        for token in re.finditer(r"--token(?:-file)?(?:=|\s+)([^\s#]+)", line):
            value = token.group(1).strip("'\"")
            is_placeholder = (value.startswith("<") and value.endswith(">")) or value.startswith("$") or value.startswith("${")
            if not is_placeholder:
                fail("registry-credential-literal", f"Literal registry token argument at {relative}:{number}; use a placeholder or environment variable")

if failures:
    print(f"Validation failed with {len(failures)} finding(s): {', '.join(sorted(set(item[0] for item in failures)))}", file=sys.stderr)
    sys.exit(1)
print(f"Validation passed: {line_count} SKILL.md lines, {len(description or '')} description characters, {len(module_products)} module rows")
PY
validation_status=$?

if [ "$RUN_COMPILE" -eq 1 ]; then
    "$SCRIPT_DIR/compile-templates.sh" --skill "$SKILL_DIR"
    compile_status=$?
    if [ "$compile_status" -ne 0 ]; then
        exit "$compile_status"
    fi
fi
exit "$validation_status"
