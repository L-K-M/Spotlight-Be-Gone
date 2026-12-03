# Changelog

All notable changes to Spotlight Be Gone are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The package compiles in the Swift 6 language mode, so a data race is a build
  error for every target. Building from source now needs Swift 6.0 or later
  (Xcode 16); the app still runs on macOS 14 or later.
- CPU activity now reports the CPU time each process used since the previous
  sample, taken every three seconds. The earlier figures were `ps`'s decaying
  average over up to a minute, which flattened short spikes and lingered after
  indexing had stopped. The System service page shows the same reading instead
  of a second, differently averaged process query.

### Fixed

- **Remembered drives** keeps listing the healthy rules when one saved rule is
  unreadable or has an unexpected format. The problem is shown on that rule,
  which can still be forgotten. Earlier, one such file hid every rule.
- A confirmed change no longer disappears silently when the periodic status
  refresh happened to be running. The action waits for that refresh to finish,
  so the refresh cannot publish a stale snapshot over the action's result.
- A password helper that refuses to show its prompt, because the request did
  not come from the packaged app, is reported as a failure with its reason.
  It used to be reported as a cancelled action.

### Added

- An optional menu bar item (Settings, off by default) with the live Spotlight
  Indexer CPU. While it is shown the app keeps running after its window is
  closed and measures every ten seconds in the background.
- The action log keeps the last 200 changes across relaunches in
  `~/Library/Application Support/Spotlight Be Gone/Action Log.json`.
- The sidebar reopens on the page that was last used, falling back to CPU
  activity when that disk is not connected. ⌘1 to ⌘4 switch between the fixed
  pages, and the sidebar footer shows the app version next to macOS.
- **Remembered drives** saves an indexing-off rule for each selected volume
  UUID. The dedicated Spotlight Drive Monitor checks on startup, reconnect,
  and at one-minute intervals while the Mac is awake. Its panel shows connected
  and offline rules, background registration, and reported check failures.
- Added removable-volume consent for the monitor and an optional Full Disk
  Access path for system-wide checks. Forgetting the final rule removes the
  shared monitor from `/Library/PrivilegedHelperTools`.
- `scripts/build.sh` (including `--install`) and `scripts/release.sh` over the
  shared lkm-build and lkm-release engines; CI; a tag-triggered release
  workflow that publishes universal (Apple silicon and Intel) zip and disk
  image downloads; Dependabot; the GLM review workflow; and the `AGENTS.md`
  and `CLAUDE.md` agent briefs.

## [1.2] - 2026-12-01

Released as the tag `v1.2`. The version in `Info.plist` was later bumped to
1.2.0 without a tag; the next `scripts/release.sh X.Y.Z` lines the two up.

### Added

- Native macOS app (macOS 14 or later) for checking Spotlight's CPU use and
  controlling indexing.
- CPU activity sampled every three seconds while the window is open. The
  Spotlight Indexer row sums `mdworker`, `mdworker32` and `mdworker_shared`;
  the table also tracks `mds`, `mds_stores`, `corespotlightd` and Spotlight
  knowledge workers, with one core as 100%.
- Per-volume controls through `mdutil`: turn indexing off or on, disable
  searches, remove the index and rebuild it. The authorized command re-checks
  the volume's mount point and UUID before it runs, and removing or rebuilding
  an index also requires the matching indexing state.
- Controls for the `com.apple.metadata.mds` service through `launchctl`:
  unload, load, disable and enable its launch policy, alongside the System
  Integrity Protection status.
- A confirmation before every change that shows the target and the exact
  command, and a session action log that records whether the refreshed state
  verified the change.
- Disk changes on non-startup volumes: choose the disk in the macOS file
  panel (remembered for the session). Indexing switches try your own access
  first; otherwise `sudo` asks for the administrator password or smart card
  through the bundled askpass helper, and the change is verified against the
  refreshed Spotlight policy.
- **Remove index** shows the space the disk's Spotlight index occupies, with
  **Refresh index size**, **Measure as administrator** for restricted
  directories, and a shortcut to Full Disk Access. On the startup disk, both
  the legacy index location and the newer BootVolume store are checked.
- When System Integrity Protection refuses to unload the Spotlight service,
  the log explains the refusal and further unload attempts are disabled for
  the session while SIP stays enabled.
- Indexing policies for all disks are read in one `mdutil -a -s` pass, and a
  status probe that macOS holds, as on a removable disk, is abandoned after
  its deadline instead of stalling the refresh.
- A pest-control look: a screen-printed badge, theme colours and a new app
  icon.
