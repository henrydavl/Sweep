# Sweep

A small CleanMyMac replacement that does the two things worth doing: uninstall
an app *completely*, and find the data other apps left behind.

No subscription, no "system optimisation" theatre, no fake scan animations.

## What it does

| Scanner | Finds |
|---|---|
| **Uninstall** | Every file belonging to one app — the bundle plus leftovers across ~18 locations in `~/Library` and `/Library` |
| **Leftovers** | Identifier-named data with no matching installed app — what accumulates when you uninstall by dragging to the Trash |
| **System Junk** | Rebuildable caches, old logs, the Trash, and launch agents pointing at binaries that no longer exist |
| **Developer** | Xcode `DerivedData`, device support, SwiftPM/CocoaPods/Homebrew caches |

## Safety model

Cleaners are dangerous by nature, so the design is built around three rules.

**1. Everything goes to the Trash.** Removal uses `FileManager.trashItem`, never
`unlink`. Permanent deletion is opt-in and is *refused outright* for any
category that could hold your data — support data, preferences, web data.

**2. Confidence is graded, and only certainty is pre-selected.**

| Grade | Meaning | Pre-selected |
|---|---|---|
| `exact` | Bundle-identifier match, or a location owned by definition | yes |
| `likely` | Team-prefixed group container, or a folder named after the app | no |
| `fuzzy` | Name similarity only | no, and hidden by default |

Every item shows *why* it matched. You should never have to guess.

**3. The denylist is checked twice.** Once when a scanner emits a path, and
again inside `Remover` immediately before deletion. The second check is
deliberate redundancy: a scanner bug still cannot reach your data. It refuses
keychains, iCloud Drive and other cloud-synced roots, iOS backups, unsaved
document state, Mail/Messages/Photos, simulator device data, Xcode user data,
and anything shallower than `~/Library/<dir>/<item>`. Symlinks are resolved
first, so a link inside a cache cannot be used to reach protected data.

Every removal also writes a JSON manifest to
`~/Library/Application Support/Sweep/Manifests` *before* touching the disk.

## Usage

```bash
make cli && make install     # puts `sweep` on your PATH
```

```bash
sweep scan
```

Everything is a dry run until you pass `--remove`.

```
sweep apps                 List installed applications
sweep uninstall <app>      Find everything belonging to an app
sweep orphans              Data left by apps that are already gone
sweep junk                 Caches, logs, Trash, broken launch items
sweep dev                  Xcode build products and toolchain caches
sweep scan                 junk + dev + orphans
sweep doctor               Check Full Disk Access and configuration

--remove   Actually remove (default is a dry run)
--all      Include likely and fuzzy matches
--hard     Permanent delete instead of Trash (blocked for user data)
--yes      Skip the confirmation prompt
--json     Machine-readable output
```

For the app:

```bash
make app && open build/Sweep.app
```

## Full Disk Access

Sweep **cannot be sandboxed** — reading another app's container is exactly what a
sandbox forbids — so it is direct-distribution only, never the App Store.

It also needs Full Disk Access. Without it macOS silently hides app containers
and other protected paths, and scans quietly return less. The app detects this
and shows a banner; the sidebar footer always shows the current state.

Detection reads bytes from `TCC.db`. Two weaker probes give false positives and
are not used: listing the containing directory can return an empty array instead
of an error, and `open()` on the database succeeds even when unauthorised — the
denial only surfaces on the first read.

TCC remembers the grant by bundle identifier *and* signing identity, so
`Scripts/bundle.sh` signs with a stable certificate. Put your preferred identity
in `.signing-identity`, or set `IDENTITY=`. With an ad-hoc signature the
signature changes on every build and macOS treats each build as a new app,
forcing you to re-approve after every rebuild.

## Icon

The icon is drawn in CoreGraphics (`Scripts/MakeIcon.swift`), not stored as a
bitmap, and `Scripts/bundle.sh` regenerates it on every build. Each size is
rendered from the vector source, so the 16pt menu render is as crisp as the
1024pt one instead of being a downscale.

```bash
swift Scripts/MakeIcon.swift build/Sweep.iconset
iconutil -c icns build/Sweep.iconset -o build/Sweep.icns
```

## Layout

```
Sources/SweepCore/
  Model/      ScanItem, ItemKind, Confidence, ScanResult
  Safety/     Denylist, Remover          ← the parts that must not be wrong
  Index/      AppInventory, LeftoverLocations, LeftoverMatcher, BundleIdentifier
  Scanners/   Uninstall, Orphan, Junk, DevJunk
Sources/sweep/       CLI (dependency-free, builds offline)
Sources/SweepApp/    SwiftUI app
```

`SweepCore` has no dependencies and knows nothing about UI, so the CLI is the
fast way to iterate on scanning logic and the app is a thin layer over it.

## Not done yet

- **Root-owned leftovers.** `/Library/LaunchDaemons`,
  `/Library/PrivilegedHelperTools` and package receipts are *detected* and shown
  with the `sudo` command to clear them, but not removed. Doing that properly
  needs an `SMAppService` privileged helper.
- **Freeform orphans.** The leftover scan only considers identifier-named
  entries. A folder called `~/Library/Application Support/MyThing` with no app
  behind it is skipped, because there is no reliable way to tell an abandoned
  one from a live one.
- **Unavailable simulators** need `xcrun simctl delete unavailable` — the device
  set has an index that must stay consistent, so deleting directories is wrong.
