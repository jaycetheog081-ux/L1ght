#!/usr/bin/env python3
"""Offline static checks for the L1ght iOS tweak app (no Xcode required)."""
import hashlib
import json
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
    rc = ROOT / "RemoteCall"

    # 1. required app + RemoteCall files
    needed = [
        "L1ghtApp.swift", "ContentView.swift", "HomeView.swift", "TweaksView.swift",
        "CylinderRebornView.swift", "Dock3DView.swift", "HomeTweaksView.swift",
        "AppSwitcherTweaksView.swift", "StatusBarTweaksView.swift",
        "SystemTweaksView.swift", "KernelConsoleView.swift", "LogView.swift",
        "RemoteCallModel.swift", "AccessController.swift", "DeviceGate.swift",
        "KernelcacheLoader.swift", "L1ghtLog.swift", "L1ghtTheme.swift",
        "L1ghtKeepAlive.swift", "L1ghtTerminusBridge.h", "L1ghtTerminusBridge.m",
        "BridgingHeader.h", "Info.plist",
    ]
    missing = [n for n in needed if not (app / n).is_file()]
    check("L1ght app + tweak views present", not missing, ",".join(missing))

    rc_needed = [
        "L1ghtRemoteCall.h", "L1ghtRemoteCall.m", "L1ghtLiveTweaks.h",
        "L1ghtLiveTweaks.m", "support_compat.m", "TaskRop/RemoteCall.m",
        "TaskRop/RemoteCall.h", "kexploit/offsets.m", "kexploit/kutils.m",
        "kexploit/ksafe.m", "kexploit/terminus_bridge.m", "tweaks/remote_objc.m",
        "tweaks/darksword_tweaks.m", "tweaks/darksword_layout.m",
        "tweaks/sbcustomizer.m", "tweaks/sb_walk.m", "tweaks/sb_materials.m",
        "tweaks/respring.m", "tweaks/app_switcher.m", "tweaks/appswitchergrid.m",
        "tweaks/locked_previews.m", "tweaks/silent_automations.m",
        "tweaks/switcher_autoclose.m", "tweaks/floatingdock.m",
        "tweaks/gravitylite.m", "tweaks/statbar.m", "tweaks/nsbar.m",
        "tweaks/nicebarlite.m", "tweaks/nicebarlite_traffic_counter.c",
        "tweaks/powercuff.m", "tweaks/darksword_drag.m",
        "device_profiles/remotecall_profiles.json",
    ]
    missing_rc = [n for n in rc_needed if not (rc / n).is_file()]
    check("RemoteCall engine + Cyanide tweak sources present", not missing_rc, ",".join(missing_rc))

    # 2. Info.plist identity + background audio for live tweaks
    raw = (app / "Info.plist").read_text()
    def pv(key):
        m = re.search(r"<key>" + re.escape(key) + r"</key>\s*<string>([^<]*)</string>", raw)
        return m.group(1) if m else None
    ok_info = (pv("CFBundleDisplayName") == "L1ght" and pv("CFBundleName") == "L1ght"
               and "<string>audio</string>" in raw and "UIBackgroundModes" in raw)
    check("Info.plist identity L1ght + background audio keepalive", ok_info)

    # 3. project wiring
    proj = read("project.yml")
    ok_proj = all(s in proj for s in [
        "name: L1ght", "PRODUCT_BUNDLE_IDENTIFIER: com.jaycetheog.l1ght",
        "ARCHS: arm64e", "SWIFT_OBJC_BRIDGING_HEADER: App/BridgingHeader.h",
        "- path: RemoteCall", "- path: RemoteCall/device_profiles",
        "buildPhase: resources", "Vendor/Terminus/kpf",
        "framework: Vendor/Lara/lib/libxpf.dylib", "embed: true",
        "ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon",
    ])
    check("project.yml builds App + RemoteCall + resources + universal backends", ok_proj)

    # 4. flags app removed / not a FeatureFlags app
    stale = []
    for p in sorted(app.glob("*.swift")):
        t = p.read_text(errors="replace")
        for token in ("TweakFlagsView", "TweakStore", "TweakStorage", "TweakCatalog",
                      "FeatureFlags", "Feature Flags"):
            if token in t:
                stale.append(p.name + ":" + token)
    check("FeatureFlags app removed; L1ght is a tweaks app", not stale, ",".join(stale))

    # 5. universal device gate (same windows as FilzaJailed27 / FlagFlipper)
    gate = read("App/DeviceGate.swift")
    ok_gate = all(s in gate for s in [
        "17.0–18.7.1", "26.0–26.0.1", "27.0–27.2.1",
        "L1ghtTerminusDeviceSupported(machine, build)",
        'machine.hasPrefix("iPhone18,")', 'machine.hasPrefix("iPad17,")',
    ])
    check("universal device gate covers 17-26 and 27", ok_gate)

    # 6. unified kernel API + RemoteCall bridge
    hdr = read("App/L1ghtTerminusBridge.h")
    impl = read("App/L1ghtTerminusBridge.m")
    unified = [
        "L1ghtKernelBackendName", "L1ghtKernelSessionStart", "L1ghtKernelSessionStop",
        "L1ghtKernelIsActive", "L1ghtKernelProbe", "L1ghtKernelRead64", "L1ghtKernelWrite64",
        "L1ghtKernelReadBuffer", "L1ghtKernelWriteBuffer", "L1ghtKernelInfoSummary",
    ]
    missing_decl = [f for f in unified if f not in hdr]
    missing_def = [f for f in unified if not re.search(r"\b" + re.escape(f) + r"\s*\(", impl)]
    check("unified kernel API declared + implemented", not missing_decl and not missing_def,
          ",".join(missing_decl + missing_def))

    # 7. Terminus universal gate + KPF dynamic profile path
    gate_fn = impl[impl.find("BOOL L1ghtTerminusDeviceSupported"):impl.find("NSString *L1ghtTerminusTargetName")]
    tprof = read("Vendor/Terminus/krw/target_profile.m")
    ok_dynamic = (
        'hasPrefix:@"iPhone"' in gate_fn and 'hasPrefix:@"iPad"' in gate_fn
        and 'hasPrefix:@"24A"' in gate_fn and 'hasPrefix:@"24B"' in gate_fn
        and "KRWTargetProfileFind" not in gate_fn
        and "KRWTargetProfileFromPatchfinder" in tprof
        and len(list((ROOT / "Vendor/Terminus/resources").glob("*.hwx"))) >= 8
        and "L1ghtVMStatistics64" in read("Vendor/Terminus/krw/krw.m")
    )
    check("Terminus gate universal + KPF dynamic profiles + SDK fix", ok_dynamic)

    # 8. RemoteCall engine adapts to L1ght + carries universal profile table
    rch = read("RemoteCall/L1ghtRemoteCall.h")
    rcm = read("RemoteCall/L1ghtRemoteCall.m")
    tbridge = read("RemoteCall/kexploit/terminus_bridge.m")
    ok_rc = all(s in rch for s in [
        "L1ghtRemoteCallStart", "L1ghtRemoteCallRunInSession", "L1ghtRemoteCallRespring",
        "L1ghtRemoteCallApplyDarkSword", "L1ghtRemoteCallApplyLayout",
        "L1ghtRemoteCallApplySBCustomizer", "L1ghtRemoteCallApplyGridSwitcher",
        "L1ghtRemoteCallApplyFloatingDock", "L1ghtRemoteCallApplyLockedPreviews",
        "L1ghtRemoteCallSetSilentAutomations", "L1ghtRemoteCallApplyAutoClose",
        "L1ghtRemoteCallApplyGravity", "L1ghtRemoteCallPowercuff",
        "L1ghtRemoteCallApplyStatBar", "L1ghtRemoteCallApplyNSBar",
        "L1ghtRemoteCallApplyNiceBar", "L1ghtRemoteCallApplyMaterials",
    ]) and "L1ghtKernelBackendName" in rcm and "L1ghtRemoteCallRunInSession" in rcm
    check("RemoteCall manager + Cyanide tweak wrappers declared/implemented", ok_rc)
    ok_tb = all(s in tbridge for s in [
        "L1ghtTerminusBridge.h", "L1ghtTerminusDeviceSupported",
        "L1ghtKernelSessionStart", "L1ghtKernelReadBuffer", "L1ghtKernelWriteBuffer",
        "remotecall_profiles.json", "remotecall_profile_description",
        "krw_process_layout",
    ])
    check("RemoteCall bridge uses L1ght kernel + universal JSON profile loader", ok_tb)

    # 9. universal RemoteCall profile table
    try:
        prof = json.loads(read("RemoteCall/device_profiles/remotecall_profiles.json"))["profiles"]
        builds = {v.get("build") for v in prof.values()}
        versions = {v.get("version") for v in prof.values()}
        ok_prof = len(prof) >= 1500 and "24A446" in builds and "24B156" in builds and {"27.0", "27.2.1"}.issubset(versions)
        check("universal RemoteCall offsets table covers all 27.x device/build pairs", ok_prof,
              f"entries={len(prof)} builds={len(builds)}")
    except Exception as e:
        check("universal RemoteCall offsets table covers all 27.x device/build pairs", False, str(e))

    # 10. no duplicate symbol space between DarkSword/Lara and RemoteCall
    rc_files = [p for p in rc.rglob("*") if p.is_file() and p.suffix in (".m", ".h", ".c")]
    leaks = []
    for p in rc_files:
        t = p.read_text(errors="replace")
        for pat in (r"\boff_[a-z0-9_]+\b", r"\boffsets_init\b", r"\bproc_self\b", r"\btask_self\b",
                    r"\bproc_task\b", r"\bproc_find_by_name\b", r"\bdisable_excguard_kill\b",
                    r"\bthread_get_t_tro\b", r"\bgIsPACSupported\b", r"\bgIsA18Above\b"):
            if re.search(pat, t):
                leaks.append(p.name + ":" + pat)
                break
    check("RemoteCall symbols isolated (rc_ prefix) from DarkSword/Lara symbols", not leaks, ",".join(leaks[:4]))

    # 11. L1ght originals: Cylinder Reborn + Dock 3D
    live = read("RemoteCall/L1ghtLiveTweaks.m")
    liveh = read("RemoteCall/L1ghtLiveTweaks.h")
    ok_cyl = all(s in live for s in [
        "L1ghtCylinderRebornStart", "L1ghtCylinderRebornStop", "L1ghtCylinderRebornActive",
        "cyl_resolve_in_session", "cyl_tick_in_session", "setTransform:", "setOpacity:",
        "contentOffset", "L1ghtDock3DStart", "L1ghtDock3DStop", "L1ghtDock3DActive",
        "dock3d_tick_in_session", "L1ghtLiveStatBarStart", "L1ghtLiveNSBarStart",
        "L1ghtLiveStopAll",
    ])
    ok_cyl_ui = all(s in read("App/CylinderRebornView.swift") for s in
                    ["Cylinder Reborn", "Cube", "Page Turn", "Fade", "Zoom", "Wave", "L1ghtCylinderRebornStart"]) \
               and all(s in read("App/Dock3DView.swift") for s in ["Dock 3D", "L1ghtDock3DStart", "intensity"])
    check("L1ght originals: Cylinder Reborn (5 styles) + Dock 3D", ok_cyl and ok_cyl_ui)

    # 11b. MobileGoose RemoteCall port + scoped fast IO
    ok_goose = all(x in live for x in ["L1ghtMobileGooseStart", "L1ghtMobileGooseStop", "goose_resolve_in_session", "goose_tick_in_session", "goose_nsstring"])
    ok_fast = all(x in read("RemoteCall/L1ghtRemoteCall.m") for x in ["RCRunFastLocked"]) and "L1ghtKernelFastIOBegin" in read("App/L1ghtTerminusBridge.m")
    check("MobileGoose RemoteCall port + scoped Terminus fast-IO session", ok_goose and ok_fast and "MobileGooseView" in read("App/TweaksView.swift"))

    # 12. Cyanide tweak coverage in UI
    ui_all = "".join(read(f"App/{f}") for f in [
        "TweaksView.swift", "HomeTweaksView.swift", "AppSwitcherTweaksView.swift",
        "StatusBarTweaksView.swift", "SystemTweaksView.swift",
    ])
    expected_ui = ["DarkSword", "Layout Extras", "Dock & Grid", "Materials", "Grid App Switcher",
                   "Floating Dock", "Locked App Previews", "Auto-Close Switcher Cards",
                   "StatBar", "NSBar", "NiceBar Lite", "Gravity Lite", "Powercuff",
                   "Drag Coefficient", "Silent Automations", "Respring"]
    missing_ui = [s for s in expected_ui if s not in ui_all]
    check("Cyanide/Lara tweak UI coverage", not missing_ui, ",".join(missing_ui))

    # 13. live tweak loop + background keepalive
    ok_live = ("L1ghtLiveStatBarStart" in read("App/StatusBarTweaksView.swift")
               and "L1ghtLiveNSBarStart" in read("App/StatusBarTweaksView.swift")
               and "L1ghtKeepAlive.shared.start()" in read("App/ContentView.swift")
               and "AVAudioPlayer" in read("App/L1ghtKeepAlive.swift")
               and "UIBackgroundModes" in raw)
    check("live loops + silent background audio keepalive wired", ok_live)

    # 14. vendored libs + licenses
    expected_sha = {
        "Vendor/Lara/lib/libxpf.dylib": "e87d0469bc542e1403531cf7d4f027335d514882c78b5a80cb750c5e6f310a30",
        "Vendor/Lara/lib/libgrabkernel2.dylib": "fb27032f7a9401b52ba94821de301aa2a57e3f61fc67bf464db3ce4075b52a4e",
    }
    bad = [rel for rel, sha in expected_sha.items()
           if not (ROOT / rel).is_file() or hashlib.sha256((ROOT / rel).read_bytes()).hexdigest() != sha]
    check("vendored Lara dylibs match pinned SHA-256", not bad, ",".join(bad))
    lic = read("LICENSE").upper()
    notices = read("THIRD_PARTY_NOTICES.md")
    ok_lic = ("GNU AFFERO GENERAL PUBLIC LICENSE" in lic
              and all(s in notices for s in ["FlagFlipper", "Lara", "Terminus", "Cyanide", "FilzaJailed27"])
              and (ROOT / "Vendor/Terminus/LICENSE.txt").is_file())
    check("AGPL/GPL licenses and tweak credits retained", ok_lic)

    # 15. CI workflow
    wf = read(".github/workflows/build.yml")
    ok_ci = all(s in wf for s in [
        "xcodegen generate", "xcodebuild -project L1ght.xcodeproj -scheme L1ght",
        "ARCHS=arm64e", "L1ght-unsigned.ipa", "Payload/L1ght.app/L1ght",
        "actions/upload-artifact@v4",
    ])
    check("CI builds and uploads unsigned L1ght IPA", ok_ci)

    # 16. README documents tweak focus + universal support + originals
    readme = read("README.md")
    ok_readme = all(s in readme for s in [
        "Universal device support", "27.0–27.2.1", "17.0–18.7.1", "26.0–26.0.1",
        "Terminus", "DarkSword", "RemoteCall", "Cylinder Reborn", "Dock 3D",
        "FilzaJailed27", "FlagFlipper", "Cyanide", "Lara",
    ])
    check("README documents tweaks, Cylinder Reborn/Dock 3D and universal support", ok_readme)

    # 17. ObjC braces balanced for new files
    def strip_code(text):
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        text = re.sub(r"//[^\n]*", "", text)
        text = re.sub(r'@"(?:\\.|[^"\\])*"', '""', text)
        text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
        return text
    bad_braces = []
    for rel in ["App/L1ghtTerminusBridge.m", "RemoteCall/L1ghtRemoteCall.m",
                "RemoteCall/L1ghtLiveTweaks.m", "RemoteCall/kexploit/terminus_bridge.m"]:
        c = strip_code(read(rel))
        if c.count("{") != c.count("}") or c.count("(") != c.count(")"):
            bad_braces.append(rel)
    check("new ObjC files have balanced braces/parens", not bad_braces, ",".join(bad_braces))

    print("\n" + ("ALL L1GHT CHECKS PASSED" if FAIL == 0 else f"{FAIL} CHECK(S) FAILED"))
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
