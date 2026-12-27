#!/usr/bin/env python3
"""Offline static checks for the L1ght iOS project (no Xcode required)."""
import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FAIL = 0


def check(name, ok, detail=""):
    global FAIL
    print(("PASS  " if ok else "FAIL  ") + name + (" - " + detail if detail else ""))
    if not ok:
        FAIL += 1


def read(rel):
    return (ROOT / rel).read_text(errors="replace")


def main():
    app = ROOT / "App"

    # 1. required app files
    needed = [
        "L1ghtApp.swift", "ContentView.swift", "HomeView.swift", "KernelConsoleView.swift",
        "LogView.swift", "TweakFlagsView.swift", "AccessController.swift", "DeviceGate.swift",
        "KernelcacheLoader.swift", "L1ghtLog.swift", "L1ghtTheme.swift", "TweakCatalog.swift",
        "TweakStorage.swift", "TweakStore.swift", "L1ghtTerminusBridge.h",
        "L1ghtTerminusBridge.m", "BridgingHeader.h", "Info.plist",
    ]
    missing = [n for n in needed if not (app / n).is_file()]
    check("L1ght app sources present", not missing, ",".join(missing))

    # 2. Info.plist identity (regex instead of pyexpat, which is broken in some sandboxes)
    try:
        raw = (app / "Info.plist").read_text()
        def plist_value(key):
            m = re.search(r"<key>" + re.escape(key) + r"</key>\s*<string>([^<]*)</string>", raw)
            return m.group(1) if m else None
        ok = (plist_value("CFBundleDisplayName") == "L1ght"
              and plist_value("CFBundleName") == "L1ght"
              and plist_value("CFBundleShortVersionString") == "1.0.0"
              and raw.count("<dict>") == raw.count("</dict>"))
        check("Info.plist identity is L1ght 1.0.0", ok,
              f"name={plist_value('CFBundleDisplayName')} version={plist_value('CFBundleShortVersionString')}")
    except Exception as e:
        check("Info.plist identity is L1ght 1.0.0", False, str(e))

    # 3. project.yml wiring
    proj = read("project.yml")
    ok_proj = all(s in proj for s in [
        "name: L1ght", "PRODUCT_BUNDLE_IDENTIFIER: com.jaycetheog.l1ght",
        "ARCHS: arm64e", "deploymentTarget:\n    iOS: '17.0'",
        "SWIFT_OBJC_BRIDGING_HEADER: App/BridgingHeader.h",
        "Vendor/Lara/kexploit/darksword.m", "Vendor/Terminus/krw",
        "Vendor/Terminus/kaslr", "Vendor/Terminus/libgrabkernel2/src",
        "Vendor/Terminus/partial/src", "Vendor/Terminus/resources",
        "framework: Vendor/Lara/lib/libxpf.dylib", "embed: true",
        "ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon",
    ])
    check("project.yml wires L1ght, DarkSword/Lara and Terminus", ok_proj)
    icon = app / "Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
    ok_icon = icon.is_file() and icon.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n" and icon.stat().st_size > 50000
    check("L1ght app icon asset present", ok_icon, f"size={icon.stat().st_size if icon.is_file() else 0}")

    # 4. unified device gate / universal ranges
    gate = read("App/DeviceGate.swift")
    ok_gate = all(s in gate for s in [
        "17.0–18.7.1", "26.0–26.0.1", "27.0–27.2.1",
        "L1ghtTerminusDeviceSupported(machine, build)",
        'machine.hasPrefix("iPhone18,")', 'machine.hasPrefix("iPad17,")',
        "return !machine.hasPrefix(\"iPhone18,\") && !machine.hasPrefix(\"iPad17,\")",
    ])
    check("DeviceGate admits the universal 17-26 + 27 windows", ok_gate)

    # 5. no stale FlagFlipper code identifiers in the app layer
    stale = []
    for p in sorted(app.glob("*")):
        if p.suffix in (".swift", ".h", ".m", ".plist"):
            t = p.read_text(errors="replace")
            for token in ("FlagFlipperView", "FlagStore", "FlagCatalog", "FlagStorage",
                          "FlagRecord", "FlagID", '"TerminusBridge.h"', "FFTerminusPrepare"):
                if token in t:
                    stale.append(p.name + ":" + token)
    check("app layer renamed to L1ght", not stale, ",".join(stale))

    # 6. bridge exports and unified kernel facade definitions
    hdr = read("App/L1ghtTerminusBridge.h")
    impl = read("App/L1ghtTerminusBridge.m")
    unified = [
        "L1ghtKernelBackendName", "L1ghtKernelSessionStart", "L1ghtKernelSessionStop",
        "L1ghtKernelIsActive", "L1ghtKernelProbe", "L1ghtKernelRead64", "L1ghtKernelWrite64",
        "L1ghtKernelProfileDescription", "L1ghtKernelInfoSummary", "L1ghtKernelBaseAddress",
        "L1ghtKernelSlideValue", "L1ghtKernelOurProc", "L1ghtKernelOurTask",
    ]
    missing_decl = [f for f in unified if f not in hdr]
    missing_def = [f for f in unified if not re.search(r"\b" + re.escape(f) + r"\s*\(", impl)]
    check("unified kernel API declared", not missing_decl, ",".join(missing_decl))
    check("unified kernel API implemented", not missing_def, ",".join(missing_def))
    ok_backends = all(s in impl for s in [
        "krw_init", "krw_kreadbuf", "krw_kwritebuf", "krw_run_probe", "krw_sandbox_issue_tokens",
        "ds_is_ready", "ds_kreadbuf", "ds_kwritebuf", "ds_get_kernel_base",
        "KRWTargetProfileFromPatchfinder" if False else "KRWTargetProfileFind",
        "KRWTargetIdentifier", "L1ghtTerminusDeviceSupported",
        'hasPrefix:@"24A"', 'hasPrefix:@"24B"',
    ])
    check("bridge drives both Terminus and DarkSword KRW", ok_backends)

    # 6b. vendored DarkSword hook resolves renamed L1ght bridge symbols
    ds = read("Vendor/Lara/kexploit/darksword.m")
    ok_ds = ('#import "L1ghtTerminusBridge.h"' in ds
             and "FFTerminusIsActive" not in ds and "L1ghtTerminusIsActive" in ds
             and "L1ghtTerminusKRead" in ds and "L1ghtTerminusKWrite" in ds)
    check("vendored DarkSword uses L1ght bridge symbols", ok_ds)

    # 7. universal Terminus gate: build prefixes, no static machine allow-list
    gate_fn = impl[impl.find("BOOL L1ghtTerminusDeviceSupported"):impl.find("NSString *L1ghtTerminusTargetName")]
    ok_universal = (
        'hasPrefix:@"iPhone"' in gate_fn and 'hasPrefix:@"iPad"' in gate_fn
        and 'hasPrefix:@"24A"' in gate_fn and 'hasPrefix:@"24B"' in gate_fn
        and "KRWTargetProfileFind" not in gate_fn
    )
    check("Terminus gate is universal (no static device allow-list)", ok_universal)

    # 8. dynamic profile path present in vendored Terminus
    tprof = read("Vendor/Terminus/krw/target_profile.m")
    kpf = read("Vendor/Terminus/kpf/kpf.c")
    ok_dynamic = ("KRWTargetProfileFromPatchfinder" in tprof and "KRWTargetIdentifier" in tprof
                  and "kpf_" in kpf and len(list((ROOT / "Vendor/Terminus/resources").glob("*.hwx"))) >= 8)
    check("vendored Terminus has KPF dynamic profile + HWX carriers", ok_dynamic)

    # 8b. Terminus wire struct is SDK-independent (builds with iPhoneOS 18 SDK)
    krw = read("Vendor/Terminus/krw/krw.m")
    ok_sdk = ("L1ghtVMStatistics64" in krw and "kL1ghtHostVMInfo64Count = 0x68" in krw
              and "sizeof(vm_statistics64_data_t) == 0x1a0" not in krw)
    check("Terminus HOST_VM_INFO64 wire layout builds on iOS 18 SDK", ok_sdk)

    # 9. kernel console UI wiring and safety confirmation
    kern = read("App/KernelConsoleView.swift")
    ok_kern = all(s in kern for s in [
        "L1ghtKernelSessionStart", "L1ghtKernelSessionStop", "L1ghtKernelProbe",
        "L1ghtKernelRead64", "L1ghtKernelWrite64", "showWriteConfirm",
        'alert("Write kernel memory?"', "readback", "L1ghtKernelInfoSummary",
    ])
    check("kernel console: read/write + probe + write confirmation + readback", ok_kern)

    # 10. FeatureFlags storage safety and UI
    store = read("App/TweakStorage.swift")
    flags = read("App/TweakFlagsView.swift")
    cat = read("App/TweakCatalog.swift")
    ok_flags = all(s in store for s in [
        "FeatureFlags", "hasOwnershipReceipts", "repairOwnership", "L1ghtFileSetOwner",
        "L1ghtTerminusWriteSessionBegin", "rename(", "readback differs",
    ]) and "Force On" in flags and "Add custom flag" in flags and "parseDomain" in cat
    check("FeatureFlags edits are guarded, atomic and verified", ok_flags)

    # 11. access controller backend selection and debugger gate
    acc = read("App/AccessController.swift")
    ok_acc = all(s in acc for s in [
        "DeviceGate.usesTerminus", "prepareTerminus", "prepareDarkSword",
        "L1ghtTerminusPrepare", "ds_run", "sbx_escape", "isDebugged",
        "KernelcacheLoader.fetch()", "dlkcache()", "L1ghtTerminusLastError",
    ])
    check("AccessController selects Terminus or DarkSword and blocks debuggers", ok_acc)

    # 12. vendored libs pinned
    expected = {
        "Vendor/Lara/lib/libxpf.dylib": "e87d0469bc542e1403531cf7d4f027335d514882c78b5a80cb750c5e6f310a30",
        "Vendor/Lara/lib/libgrabkernel2.dylib": "fb27032f7a9401b52ba94821de301aa2a57e3f61fc67bf464db3ce4075b52a4e",
    }
    bad = []
    for rel, sha in expected.items():
        p = ROOT / rel
        if not p.is_file() or hashlib.sha256(p.read_bytes()).hexdigest() != sha:
            bad.append(rel)
    check("vendored Lara dylibs match pinned SHA-256", not bad, ",".join(bad))

    # 13. licenses and attribution present
    lic = read("LICENSE")
    notices = read("THIRD_PARTY_NOTICES.md")
    ok_lic = ("GNU AFFERO GENERAL PUBLIC LICENSE" in lic.upper()
              and "FlagFlipper" in notices and "Terminus" in notices and "Lara" in notices
              and (ROOT / "Vendor/Terminus/LICENSE.txt").is_file()
              and (ROOT / "Vendor/Lara/README.md").is_file())
    check("AGPL/GPL licenses and third-party notices retained", ok_lic)

    # 14. CI workflow packages an unsigned IPA
    wf = read(".github/workflows/build.yml")
    ok_ci = all(s in wf for s in [
        "xcodegen generate", "xcodebuild -project L1ght.xcodeproj -scheme L1ght",
        "ARCHS=arm64e", "L1ght-unsigned.ipa", "Payload/L1ght.app/L1ght",
        "actions/upload-artifact@v4",
    ])
    check("CI builds and uploads unsigned L1ght IPA", ok_ci)

    # 15. README documents universal support + credits
    readme = read("README.md")
    ok_readme = all(s in readme for s in [
        "Universal device support", "27.0–27.2.1", "17.0–18.7.1", "26.0–26.0.1",
        "Terminus", "DarkSword", "FilzaJailed27", "FlagFlipper", "FeatureFlags", "Kernel R/W",
    ])
    check("README documents universal matrix and credits", ok_readme)

    # 16. rough ObjC brace balance for the bridge (ignores strings/comments coarsely)
    def strip_code(text):
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        text = re.sub(r"//[^\n]*", "", text)
        text = re.sub(r'@"(?:\\.|[^"\\])*"', '""', text)
        text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
        return text
    code = strip_code(impl)
    ok_braces = code.count("{") == code.count("}") and code.count("(") == code.count(")")
    check("ObjC bridge braces/parens balanced", ok_braces,
          f"braces {code.count('{')}/{code.count('}')} parens {code.count('(')}/{code.count(')')}")

    print("\n" + ("ALL L1GHT CHECKS PASSED" if FAIL == 0 else f"{FAIL} CHECK(S) FAILED"))
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
