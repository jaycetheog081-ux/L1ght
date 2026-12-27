# L1ght third-party notices

L1ght is licensed under the GNU Affero General Public License v3.0 (see
`LICENSE`). It builds on the following research projects; their license files
and notices are retained in `Vendor/` and `RemoteCall/`.

## Cyanide

- Source: https://github.com/kolbicz/Cyanide (Penumbra snapshot used as
  reference: https://github.com/soci-art/penumbra)
- License: AGPL-3.0
- Used for: the TaskRop RemoteCall engine, universal device-profile layout,
  and the tweak implementations under `RemoteCall/tweaks/` (DarkSword patches,
  SBCustomizer, Layout Extras, StatBar, NSBar, NiceBar Lite, Gravity Lite,
  Powercuff, Floating Dock, Locked Previews, Silent Automations, Auto-Close
  Switcher Cards, App Switcher Grid, SpringBoard Materials, Respring).

## Lara / DarkSword

- Source: https://github.com/rooootdev/lara (pinned by FlagFlipper at
  `879e3fae0822776d1f75f91d9f2d1aee505f339e`)
- License: AGPL-3.0
- Vendored under `Vendor/Lara/` with `libxpf.dylib` and `libgrabkernel2.dylib`
  as described in `Vendor/Lara/README.md`. L1ght adds the universal device
  gate and uses Lara's DarkSword path for iOS 17–26 access.

## FlagFlipper

- Source: https://github.com/RomashkaTea/ios-flagflipper
- License: AGPL-3.0
- Used for: the universal device-gate pattern, the Terminus bridge structure
  and the vendored Terminus layout.

## Terminus

- Sources: https://github.com/Revealer-team/Terminus and the enhanced
  Terminus integration in https://github.com/34306/FilzaJailed27
- License: GPL-3.0 with Terminus exceptions (see `Vendor/Terminus/LICENSE.txt`)
- Vendored under `Vendor/Terminus/`: ANE kernel read/write, KASLR disclosure
  resolver, exact-build KPF patchfinder, dynamic target-profile derivation,
  MTE-aware HWX handling, zero-only sandbox-token issuance, HWX carriers.

## libgrabkernel2 / partial

- libgrabkernel2 by Alfie CG — MIT (see `Vendor/Terminus/libgrabkernel2/LICENSE`)
- partial by Dhinak G — MIT (see `Vendor/Terminus/partial/LICENSE`)

## Credits

BreadJS, Ascend, GK1899 (ElNino), 34306 (FilzaJailed27), rooootdev (Lara),
kolbicz and seo (Cyanide), the Terminus team, opa334 (XPF/krw),
wh1te4ever (darksword-kexploit-fun), and RomashkaTea (FlagFlipper).
