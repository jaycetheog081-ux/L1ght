# L1ght third-party notices

L1ght is licensed under the GNU Affero General Public License v3.0 (see
`LICENSE`). It builds on the following research projects; their license files
and notices are retained in `Vendor/`.

## FlagFlipper

- Source: https://github.com/RomashkaTea/ios-flagflipper
- License: AGPL-3.0
- Used for: the guarded FeatureFlags storage/update flow (`TweakCatalog`,
  `TweakStorage`, `TweakStore`), the universal device gate, the Terminus
  bridge structure, and the vendored access layout. L1ght renames the app
  layer, adds the unified Terminus/DarkSword kernel R/W console and the
  L1ght home/log UI.

## Lara / DarkSword

- Source: https://github.com/rooootdev/lara (pinned by FlagFlipper at
  `879e3fae0822776d1f75f91d9f2d1aee505f339e`)
- License: AGPL-3.0
- Vendored under `Vendor/Lara/` with `libxpf.dylib` and `libgrabkernel2.dylib`
  as described in `Vendor/Lara/README.md`.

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
opa334 (XPF/krw), wh1te4ever (darksword-kexploit-fun), and the Terminus team.
