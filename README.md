# L1ght

L1ght is a universal iOS tweak app built on kernel read/write and TaskRop
RemoteCall. It is not a FeatureFlags editor: tweaks are applied directly into
SpringBoard through a live kernel-assisted remote-call session, in the same
style as Cyanide and Lara.

## Tweaks

### L1ght originals (not in Lara or Cyanide)

- **Cylinder Reborn** — 3D Home Screen page transitions. Five effects: **Cube**,
  **Page Turn**, **Fade**, **Zoom**, and **Wave**. A live RemoteCall loop reads
  the Home Screen scroll view's `contentOffset` and writes CATransform3D
  matrices and opacity onto every `SBIconListView` page layer. Stop or respring
  restores stock scrolling.
- **Dock 3D** — perspective-tilted Dock with depth and elevated placement. It
  writes a CATransform3D to the Dock's layer and re-applies it periodically so
  SpringBoard layout passes do not flatten it.

### Cyanide tweaks

- **Home Screen** — Disable App Library, Disable Icon Fly-In, Hide New App Dots,
  Zero Wake Animation, Zero Backlight Fade, Double Tap to Lock; Layout Extras
  (home/dock padding and icon scaling); SBCustomizer (dock icon count, home
  grid columns/rows, hide labels, arrange pages); SpringBoard Materials (clear
  Dock / Folder / Control Center backgrounds).
- **App Switcher & Multitasking** — Grid App Switcher, Floating Dock (iPad-style
  Dock on iPhone), Show Locked App Previews, Auto-Close Switcher Cards.
- **Status Bar** — StatBar (battery temperature, RAM, network, CPU), NSBar
  (Live download/upload speed pill), NiceBar Lite (custom status text slot;
  full multi-slot engine built in).
- **System & Power** — Gravity Lite (physics icons, magnitude/bounce/friction/
  resistance, shake pulse), Powercuff (thermal simulation levels),
  UI Animation Drag Coefficient, Silent Automations (hide Shortcuts automation
  banners), Respring SpringBoard.
- **Lara-style tools** — SpringBoard Materials recipe overrides and Layout
  Extras are the same functions Cyanide exposes under its Lara tools screen.

Almost every tweak lives in SpringBoard until the next respring; the
app-side live loops (Cylinder Reborn, Dock 3D, StatBar, NSBar) use a silent
background-audio keepalive so they keep running while L1ght is backgrounded.

## Universal device support

L1ght uses the same universal two-backend access model as FilzaJailed27 and
FlagFlipper.

| Firmware | Kernel backend | Devices / offsets |
| --- | --- | --- |
| iOS/iPadOS 27.0–27.2.1 (24A/24B builds) | **Terminus ANE KRW** | Any arm64e iPhone/iPad in the 24A/24B window, including A19/A20 and MTE devices. KPF derives the exact build geometry from the downloaded kernelcache when no static profile exists. |
| iOS/iPadOS 17.0–18.7.1 and 26.0–26.0.1 | **DarkSword / Lara** | arm64e iPhone/iPad, excluding A19/A19 Pro and M5 devices (MIE). Offsets resolve from the running build's kernelcache. |

RemoteCall tweaks use a bundled universal offsets table
(`RemoteCall/device_profiles/remotecall_profiles.json`, 1507 device/build
entries covering the iOS 27 range) plus per-device JSON fallbacks. The exact
machine/build is validated against Terminus's kernelcache patchfinder and the
RemoteCall profile before any write; unknown builds fail closed.

## How it works

1. **Prepare Access** runs the backend for the current firmware. On iOS 27,
   Terminus resolves KASLR, issues read-write sandbox tokens for `/` and
   `/private/var` (cached per boot), and tears its token session down. On iOS
   17–26, DarkSword brings up kernel R/W and escapes the sandbox.
2. Applying any tweak opens a **SpringBoard RemoteCall** session on demand:
   Terminus starts its kernel session, the universal RemoteCall profile loads
   `rc_off_*` fields, and TaskRop hijacks a SpringBoard thread to run Objective-C
   messages and memory writes inside SpringBoard.
3. Live tweaks (`Cylinder Reborn`, `Dock 3D`, `StatBar`, `NSBar`) run dispatch
   timers in L1ght that invoke serialized RemoteCall ticks while the silent
   audio keepalive holds the app alive in the background.
4. **Close Session** stops every live timer, restores its SpringBoard state
   where possible, and tears the RemoteCall session down. Respring clears all
   remaining SpringBoard patches.

## Build

Requirements: macOS with Xcode (iOS 17 SDK or newer), XcodeGen, and a signing
method or a way to sideload the unsigned IPA.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project L1ght.xcodeproj -scheme L1ght -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  ARCHS=arm64e ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

CI (`.github/workflows/build.yml`) builds an unsigned arm64e IPA on macOS and
uploads it as `L1ght-unsigned-ipa`. Sign and install with your usual method,
launch from the home screen without a debugger, then tap **Prepare Access**.

## Safety notes

- Kernel memory and SpringBoard internals are private and undocumented. A bad
  address or incompatible SpringBoard build can crash SpringBoard, panic the
  device or leave it boot-looping. Make a backup and keep Find My enabled.
- RemoteCall tweaks mutate live SpringBoard objects. A respring clears them;
  if SpringBoard restarts unexpectedly, reopen L1ght and prepare access again.
- Powercuff briefly takes over `thermalmonitord` with its own RemoteCall
  session; the next tweak reopens the SpringBoard session.
- Never run kernel preparation with a debugger attached.

## Repository layout

```text
App/                  SwiftUI tweak console, kernel bridge, access controller, views
RemoteCall/           TaskRop RemoteCall engine, universal profiles, Cyanide/Lara ports
RemoteCall/tweaks/    Library of tweaks (DarkSword, SBCustomizer, StatBar, ...)
Vendor/Lara/          DarkSword/Lara kernel access (AGPL-3.0)
Vendor/Terminus/      Terminus KRW/KASLR/KPF backend and HWX carriers (GPL-3.0)
project.yml           XcodeGen project definition
tests/                Offline static validation
.github/workflows/    macOS unsigned IPA build
THIRD_PARTY_NOTICES.md
```

## License and credits

L1ght is licensed under the GNU Affero General Public License v3.0.

- **Cyanide** by kolbicz / seo — RemoteCall engine, TaskRop, and the tweak
  implementations (AGPL-3.0).
- **Lara** by rooootdev — DarkSword kernel access and SpringBoard tool ideas
  (AGPL-3.0).
- **FlagFlipper** by RomashkaTea — universal device gate and Terminus bridge
  structure (AGPL-3.0).
- **Terminus** by the Revealer team and 34306/FilzaJailed27 — ANE kernel R/W,
  dynamic KPF profiles and sandbox tokens (GPL-3.0 with exceptions).
- **libgrabkernel2** by Alfie CG and **partial** by Dhinak G (MIT).

See `THIRD_PARTY_NOTICES.md` and the notices under `Vendor/`.
