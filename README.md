# L1ght

L1ght is a universal iOS tweak console built on kernel read/write:

- **Tweaks (FeatureFlags)** — browse every feature flag defined by the
  installed OS, force one on/off, use its default, or add a custom override.
  Writes are staged, ownership-safe, backed by an on-device receipt, and
  verified by readback.
- **Kernel R/W** — a live kernel read/write console with a 64-bit read, a
  confirmed 64-bit write with readback, a probe, and live kernel base/slide,
  process and task info.
- **Access / Device gate** — picks the right backend automatically for the
  running firmware and validates exact device/build support before any kernel
  write.
- **Logs** — every access and kernel action is logged on screen and mirrored
  into the Log tab.

## Universal device support

L1ght follows the same two-backend universal model as FilzaJailed27 and
FlagFlipper; no static per-device offset list is required.

| Firmware | Backend | Devices |
| --- | --- | --- |
| iOS/iPadOS 27.0–27.2.1 (24A/24B builds) | **Terminus ANE KRW** | Any arm64e iPhone/iPad in the 24A/24B window, including A19/A20 and MTE devices. Exact build geometry is validated against the downloaded kernelcache; KPF derives the target profile and offsets automatically. |
| iOS/iPadOS 17.0–18.7.1 and 26.0–26.0.1 | **DarkSword / Lara** | arm64e iPhone/iPad, excluding A19/A19 Pro (iPhone18,x) and M5 iPads (iPad17,x), which DarkSword cannot run on. Offsets are resolved from the running build's kernelcache. |

What "universal" means here:

- **No hardcoded "supported target" allow-list.** On iOS 27, Terminus first
  looks for an exact static profile; if none exists, `libgrabkernel2` fetches
  the exact-build kernelcache, KPF resolves the layout, and
  `KRWTargetProfileFromPatchfinder` builds the profile. Unknown geometry fails
  closed before any write.
- **Exact-build validation.** Beta suffixes and out-of-window builds are
  rejected; iOS 27.3+ is not admitted because the ANE parser bug is fixed in
  27.3 beta 1.
- **Device gate before work.** A debugger attached, an unsupported build, or
  a device outside the backend's range blocks preparation cleanly.

## How access works

### iOS 27 — Terminus

1. `Prepare Access` initializes Terminus (`krw_init`), resolving KASLR with
   the freed-page disclosure and the exact kernelcache/KPF profile.
2. Terminus issues read-write sandbox extension tokens for `/` and
   `/private/var` using its zero-only carrier modification, then tears the KRW
   session down.
3. Tokens are consumed and cached per boot in
   `Documents/.terminus_tokens`; later launches reuse them without re-running
   the exploit.
4. The Kernel tab can start a fresh live Terminus session for kernel R/W on
   demand. FeatureFlag writes that need a directory ownership change briefly
   re-open a Terminus session, perform the APFS ownership operation, and tear
   it down again; an interrupted bulk session leaves a marker that blocks
   retries until reboot.

### iOS 17–26 — DarkSword / Lara

`Prepare Access` runs DarkSword (`ds_run`), resolves offsets from the running
build's kernelcache (via Lara's patcher or `libgrabkernel2` download), and
escapes the app sandbox (`sbx_escape`). Kernel R/W stays live for the process
lifetime, so the Kernel tab works immediately after access is ready.

## Build

Requirements: macOS with Xcode (iOS 17 SDK or newer), XcodeGen, and an Apple
development team or another way to sign the unsigned IPA.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project L1ght.xcodeproj -scheme L1ght -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  ARCHS=arm64e ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

CI (`.github/workflows/build.yml`) builds an unsigned arm64e IPA on macOS and
uploads it as `L1ght-unsigned-ipa`.

Install the IPA with your usual signing method (TrollStore, SideStore, a
development certificate, etc.), launch it from the home screen — **not** under
a debugger — and tap **Prepare Access**.

## Using the app

1. Open **L1ght → Home** and confirm the device is supported and which backend
   was selected.
2. Tap **Prepare Access** and wait. On iOS 27 the first run may download a
   ~20–80 MB exact-build kernelcache and resolve KASLR (can take a minute).
3. **Tweaks** tab: search a flag or domain, then Force On / Force Off / Use
   Default. Use **Add Flag** to create an override for a flag you know by name.
   Restart the affected app or the device for it to take effect.
4. **Kernel** tab: start a Terminus session on iOS 27 (DarkSword is already
   live on iOS 17–26), run the probe, then read or write 64-bit kernel values.
   Writes require confirmation and are read back immediately.
5. **Log** tab shows the full access/kernel transcript.

## Safety notes

- FeatureFlags and kernel memory are private, undocumented interfaces. A bad
  override or a wrong kernel address can crash an app, panic the device, or
  leave it boot-looping. Make a backup and keep Find My enabled before
  changing anything.
- Kernel writes are confirmed and read back, but readback only proves what is
  at that address after the write — it does not make a wrong address safe.
- If FeatureFlag ownership was interrupted mid-write, L1ght blocks further
  changes and offers **Repair Directory Ownership** in the Tweaks tab.
- Never run kernel preparation with a debugger attached.

## Repository layout

```text
App/                  SwiftUI app, L1ght bridge, guarded FeatureFlags storage
Vendor/Lara/          DarkSword/Lara access sources, headers, libraries (AGPL-3.0)
Vendor/Terminus/      Terminus KRW/KASLR/KPF backend and HWX carriers (GPL-3.0)
project.yml           XcodeGen project definition
tests/                Offline static validation for the project
.github/workflows/    macOS unsigned IPA build
LICENSE               AGPL-3.0
THIRD_PARTY_NOTICES.md
```

## License and credits

L1ght is licensed under the GNU Affero General Public License v3.0. It builds
on FlagFlipper (AGPL-3.0), Lara/DarkSword (AGPL-3.0), Terminus and the enhanced
FilzaJailed27 integration (GPL-3.0 with exceptions), libgrabkernel2 (MIT), and
partial (MIT). See `THIRD_PARTY_NOTICES.md` and the notices under `Vendor/`.
