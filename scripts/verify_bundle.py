#!/usr/bin/env python3
"""Verify the unsigned SpiraZip app bundle built by CI.

Usage:
    python3 scripts/verify_bundle.py <path/to/SpiraZip.app>
    python3 scripts/verify_bundle.py --simulate <output_dir> [--self-test]

On macOS CI this checks the real app bundle produced by xcodebuild: an unsigned
arm64 app with Info.plist, PrivacyInfo.xcprivacy, compiled Assets.car (AppIcon)
and zero code-signing artifacts.

`--simulate` builds a logical fake bundle from the repository sources so the
verification logic can be exercised on Linux. `--self-test` additionally mutates
copies of the simulated bundle to confirm the verifier rejects bad bundles.
"""
import argparse
import os
import plistlib
import re
import shutil
import stat
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

EXPECTED_BUNDLE_ID = "com.mr1time57.spirazip"
EXPECTED_DISPLAY_NAME = "SpiraZip"
EXPECTED_VERSION = "1.0.0"
EXPECTED_BUILD = "1"
EXPECTED_MIN_IOS = "17.0"

REQUIRED_DOCUMENT_UTIS = [
    "public.zip-archive",
    "com.mr1time57.spirazip.ipa",
    "com.mr1time57.spirazip.rar",
    "com.mr1time57.spirazip.7z",
    "public.tar-archive",
    "public.gzip-archive",
    "public.bzip2-archive",
]

FORBIDDEN_SUFFIXES = (".mobileprovision",)
FORBIDDEN_NAMES = ("_CodeSignature", "CodeResources", "archived-expanded-entitlements.xcent")


def read_project_settings():
    text = (REPO_ROOT / "project.yml").read_text(encoding="utf-8")
    version = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', text)
    build = re.search(r'CURRENT_PROJECT_VERSION:\s*"([^"]+)"', text)
    bundle = re.search(r"PRODUCT_BUNDLE_IDENTIFIER:\s*(\S+)", text)
    return (
        bundle.group(1) if bundle else EXPECTED_BUNDLE_ID,
        version.group(1) if version else EXPECTED_VERSION,
        build.group(1) if build else EXPECTED_BUILD,
    )


def verify_bundle(app_dir: Path):
    """Returns (errors, warnings, stats)."""
    errors = []
    warnings = []
    stats = {}

    bundle_id, version, build = read_project_settings()
    if bundle_id != EXPECTED_BUNDLE_ID:
        errors.append(f"project.yml bundle id {bundle_id!r} != {EXPECTED_BUNDLE_ID!r}")
    if version != EXPECTED_VERSION:
        errors.append(f"project.yml MARKETING_VERSION {version!r} != {EXPECTED_VERSION!r}")
    if build != EXPECTED_BUILD:
        errors.append(f"project.yml CURRENT_PROJECT_VERSION {build!r} != {EXPECTED_BUILD!r}")

    if not app_dir.exists() or not app_dir.is_dir():
        errors.append(f"app bundle not found: {app_dir}")
        return errors, warnings, stats

    # --- Info.plist ---
    plist_path = app_dir / "Info.plist"
    if not plist_path.exists():
        errors.append("Info.plist missing from app bundle")
        return errors, warnings, stats
    try:
        with plist_path.open("rb") as handle:
            info = plistlib.load(handle)
    except Exception as exc:  # noqa: BLE001
        errors.append(f"Info.plist is not a valid plist: {exc}")
        return errors, warnings, stats

    def expect(key, expected):
        actual = info.get(key)
        if actual != expected:
            errors.append(f"Info.plist {key} = {actual!r}, expected {expected!r}")

    expect("CFBundleIdentifier", EXPECTED_BUNDLE_ID)
    expect("CFBundleShortVersionString", EXPECTED_VERSION)
    expect("CFBundleVersion", EXPECTED_BUILD)
    expect("CFBundleDisplayName", EXPECTED_DISPLAY_NAME)
    expect("UIFileSharingEnabled", True)
    expect("LSSupportsOpeningDocumentsInPlace", True)
    expect("UISupportsDocumentBrowser", False)
    if info.get("CFBundlePackageType") != "APPL":
        errors.append(f"CFBundlePackageType = {info.get('CFBundlePackageType')!r}, expected 'APPL'")
    minimum_os = info.get("MinimumOSVersion")
    if minimum_os is not None and minimum_os != EXPECTED_MIN_IOS:
        errors.append(f"MinimumOSVersion = {minimum_os!r}, expected {EXPECTED_MIN_IOS!r}")
    if info.get("CFBundleSupportedPlatforms") not in (None, ["iPhoneOS"]):
        errors.append(f"CFBundleSupportedPlatforms = {info.get('CFBundleSupportedPlatforms')!r}")

    # --- Document types ---
    doc_types = info.get("CFBundleDocumentTypes") or []
    if not isinstance(doc_types, list) or not doc_types:
        errors.append("CFBundleDocumentTypes missing or empty")
    else:
        collected = []
        for doc in doc_types:
            collected.extend(doc.get("LSItemContentTypes") or [])
            collected.extend(doc.get("CFBundleTypeExtensions") or [])
        for uti in REQUIRED_DOCUMENT_UTIS:
            if uti not in collected:
                errors.append(f"CFBundleDocumentTypes is missing UTI {uti}")
        joined = " ".join(collected).lower()
        for ext in ("zip", "ipa", "rar", "7z", "tar", "gz", "bz2", "xz", "zst"):
            if ext not in joined:
                errors.append(f"CFBundleDocumentTypes does not declare extension {ext}")
        stats["documentUTIs"] = len(set(collected))

    imported = info.get("UTImportedTypeDeclarations") or []
    uti_ids = {decl.get("UTTypeIdentifier") for decl in imported}
    for uti in ("com.mr1time57.spirazip.ipa", "com.mr1time57.spirazip.rar", "com.mr1time57.spirazip.7z"):
        if uti not in uti_ids:
            errors.append(f"UTImportedTypeDeclarations is missing {uti}")
    for decl in imported:
        if decl.get("UTTypeIdentifier") == "com.mr1time57.spirazip.ipa":
            exts = (decl.get("UTTypeTagSpecification") or {}).get("public.filename-extension") or []
            if "ipa" not in exts:
                errors.append("ipa UTType declaration does not tag the 'ipa' extension")
    stats["importedUTIs"] = len(imported)

    # --- Executable ---
    executable_name = info.get("CFBundleExecutable") or "SpiraZip"
    executable = app_dir / executable_name
    if not executable.exists():
        errors.append(f"executable missing: {executable.name}")
    else:
        size = executable.stat().st_size
        stats["executableBytes"] = size
        if size < 200_000:
            errors.append(f"executable suspiciously small ({size} bytes)")
        if not os.access(executable, os.X_OK):
            errors.append("executable is not marked executable")

    # --- PrivacyInfo.xcprivacy ---
    privacy_path = app_dir / "PrivacyInfo.xcprivacy"
    if not privacy_path.exists():
        errors.append("PrivacyInfo.xcprivacy missing from app bundle")
    else:
        try:
            with privacy_path.open("rb") as handle:
                privacy = plistlib.load(handle)
            if privacy.get("NSPrivacyTracking") is not False:
                errors.append("PrivacyInfo: NSPrivacyTracking must be false")
            if privacy.get("NSPrivacyCollectedDataTypes"):
                errors.append("PrivacyInfo: NSPrivacyCollectedDataTypes must be empty")
            if "NSPrivacyAccessedAPITypes" not in privacy:
                errors.append("PrivacyInfo: NSPrivacyAccessedAPITypes missing")
            else:
                stats["privacyAPITypes"] = len(privacy["NSPrivacyAccessedAPITypes"])
        except Exception as exc:  # noqa: BLE001
            errors.append(f"PrivacyInfo.xcprivacy is not a valid plist: {exc}")

    # --- App icon ---
    assets_car = app_dir / "Assets.car"
    icons_info = info.get("CFBundleIcons") or {}
    primary_icon = (icons_info.get("CFBundlePrimaryIcon") or {}) if isinstance(icons_info, dict) else {}
    icon_name = primary_icon.get("CFBundleIconName") if isinstance(primary_icon, dict) else None
    icon_ok = False
    if icon_name == "AppIcon":
        icon_ok = True
    if assets_car.exists():
        car_size = assets_car.stat().st_size
        stats["assetsCarBytes"] = car_size
        if car_size < 5_000:
            errors.append(f"Assets.car suspiciously small ({car_size} bytes)")
        else:
            blob = assets_car.read_bytes()
            if b"AppIcon" in blob or b"appicon" in blob.lower():
                icon_ok = True
    else:
        errors.append("Assets.car missing from app bundle")
    if not icon_ok:
        errors.append("AppIcon not found in Assets.car or CFBundleIcons")

    # --- Unsigned checks ---
    for root, dirs, files in os.walk(app_dir):
        for name in list(dirs) + list(files):
            full = Path(root) / name
            if name in FORBIDDEN_NAMES:
                errors.append(f"code-signing artifact present: {full.relative_to(app_dir)}")
            if any(name.endswith(suffix) for suffix in FORBIDDEN_SUFFIXES):
                errors.append(f"provisioning profile present: {full.relative_to(app_dir)}")

    # --- Bundle sanity: no nested bundles requesting signature ---
    for nested in app_dir.glob("PlugIns/*.appex"):
        errors.append(f"unexpected app extension in unsigned bundle: {nested.name}")

    stats["bundleContents"] = sorted(os.listdir(app_dir))
    return errors, warnings, stats


def simulate_bundle(output_dir: Path):
    """Builds a logical fake SpiraZip.app from repository sources for Linux self-tests."""
    output_dir = output_dir.resolve()
    if output_dir.exists():
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True)
    app_dir = output_dir / "SpiraZip.app"
    app_dir.mkdir()

    bundle_id, version, build = read_project_settings()

    info_text = (REPO_ROOT / "App" / "Info.plist").read_text(encoding="utf-8")
    replacements = {
        "$(EXECUTABLE_NAME)": "SpiraZip",
        "$(PRODUCT_BUNDLE_IDENTIFIER)": bundle_id,
        "$(MARKETING_VERSION)": version,
        "$(CURRENT_PROJECT_VERSION)": build,
    }
    for key, value in replacements.items():
        info_text = info_text.replace(key, value)
    (app_dir / "Info.plist").write_text(info_text, encoding="utf-8")

    with (app_dir / "Info.plist").open("rb") as handle:
        info = plistlib.load(handle)
    info["MinimumOSVersion"] = EXPECTED_MIN_IOS
    info["CFBundleSupportedPlatforms"] = ["iPhoneOS"]
    info["CFBundleIcons"] = {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}}
    with (app_dir / "Info.plist").open("wb") as handle:
        plistlib.dump(info, handle)

    shutil.copy2(REPO_ROOT / "App" / "PrivacyInfo.xcprivacy", app_dir / "PrivacyInfo.xcprivacy")

    # Fake compiled asset catalog containing the AppIcon name.
    car = b"CAR\x00" + b"SpiraZip" + b"\x00" * 6000 + b"AppIcon" + b"\x00" * 64
    (app_dir / "Assets.car").write_bytes(car)

    executable = app_dir / "SpiraZip"
    executable.write_bytes(b"\xcf\xfa\xed\xfe" + b"\x00" * 300_000)
    executable.chmod(executable.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    return app_dir


def self_test(simulated_app: Path):
    """Mutates copies of the simulated bundle and confirms each mutation is rejected."""
    failures = []
    base_tmp = simulated_app.parent

    def mutate_and_expect_error(name, mutate):
        copy_root = base_tmp / f"tamper-{name}"
        if copy_root.exists():
            shutil.rmtree(copy_root)
        copy_root.mkdir(parents=True)
        target = copy_root / "SpiraZip.app"
        shutil.copytree(simulated_app, target)
        mutate(target)
        errors, _, _ = verify_bundle(target)
        if not errors:
            failures.append(f"self-test '{name}' was NOT rejected")
        else:
            print(f"self-test '{name}' rejected as expected: {errors[0]}")

    def add_signature(target):
        (target / "_CodeSignature").mkdir()
        (target / "_CodeSignature" / "CodeResources").write_text("x", encoding="utf-8")

    def add_profile(target):
        (target / "embedded.mobileprovision").write_bytes(b"profile")

    def break_version(target):
        with (target / "Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        info["CFBundleShortVersionString"] = "9.9.9"
        with (target / "Info.plist").open("wb") as handle:
            plistlib.dump(info, handle)

    def remove_privacy(target):
        (target / "PrivacyInfo.xcprivacy").unlink()

    def remove_icon(target):
        (target / "Assets.car").unlink()

    def toggle_tracking(target):
        privacy = target / "PrivacyInfo.xcprivacy"
        with privacy.open("rb") as handle:
            data = plistlib.load(handle)
        data["NSPrivacyTracking"] = True
        with privacy.open("wb") as handle:
            plistlib.dump(data, handle)

    def disable_filesharing(target):
        with (target / "Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        info["UIFileSharingEnabled"] = False
        with (target / "Info.plist").open("wb") as handle:
            plistlib.dump(info, handle)

    def drop_document_types(target):
        with (target / "Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        info["CFBundleDocumentTypes"] = []
        with (target / "Info.plist").open("wb") as handle:
            plistlib.dump(info, handle)

    mutate_and_expect_error("signature", add_signature)
    mutate_and_expect_error("profile", add_profile)
    mutate_and_expect_error("version", break_version)
    mutate_and_expect_error("privacy", remove_privacy)
    mutate_and_expect_error("icon", remove_icon)
    mutate_and_expect_error("tracking", toggle_tracking)
    mutate_and_expect_error("filesharing", disable_filesharing)
    mutate_and_expect_error("documenttypes", drop_document_types)

    if failures:
        for failure in failures:
            print("SELF-TEST FAILURE:", failure)
        return False
    print(f"self-test: all 8 tampered bundles were rejected")
    return True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app_dir", nargs="?", help="path to SpiraZip.app")
    parser.add_argument("--simulate", metavar="OUTPUT_DIR", help="build a fake bundle for Linux testing")
    parser.add_argument("--self-test", action="store_true", help="with --simulate: verify tampered bundles are rejected")
    args = parser.parse_args()

    if args.simulate:
        app_dir = simulate_bundle(Path(args.simulate))
        print(f"simulated bundle: {app_dir}")
    elif args.app_dir:
        app_dir = Path(args.app_dir)
    else:
        parser.error("provide <path/to/SpiraZip.app> or --simulate OUTPUT_DIR")

    errors, warnings, stats = verify_bundle(app_dir)
    for warning in warnings:
        print("WARNING:", warning)
    if errors:
        print(f"BUNDLE VERIFICATION FAILED ({len(errors)} error(s)):")
        for error in errors:
            print("  -", error)
        sys.exit(1)

    print("BUNDLE VERIFICATION PASSED")
    for key in sorted(stats):
        print(f"  {key}: {stats[key]}")

    if args.self_test:
        if not self_test(app_dir):
            sys.exit(1)


if __name__ == "__main__":
    main()
