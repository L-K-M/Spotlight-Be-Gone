# Changelog

All notable changes to Spotlight Be Gone are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Sidebar pages have keyboard shortcuts (⌘1–⌘4), volume rows show a colored
  indexing-status dot, the sidebar footer shows the app version, and the
  window restores its previous size and position.
- The action log has **Copy log** (session entries as text on the clipboard)
  and **Clear**.
- Volume pages link to **Siri & Spotlight** in System Settings, and skip the
  index-size scan entirely when the volume has no index directory.

- **Remembered drives** saves an indexing-off rule for each selected volume
  UUID. The dedicated Spotlight Drive Monitor checks on startup, reconnect,
  and at one-minute intervals while the Mac is awake. Its panel shows connected
  and offline rules, background registration, and reported check failures.
- Added removable-volume consent for the monitor and an optional Full Disk
  Access path for system-wide checks. Forgetting the final rule removes the
  shared monitor from `/Library/PrivilegedHelperTools`.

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

### Changed

- Destructive action buttons (Remove, Unload, Disable) now use a bordered
  style with a red tint instead of plain red text, so they stay readable next
  to genuinely disabled buttons.
- `scripts/build.sh` (including `--install`) and `scripts/release.sh` over the
  shared lkm-build and lkm-release engines; CI; a tag-triggered release
  workflow that publishes universal (Apple silicon and Intel) zip and disk
  image downloads; Dependabot; the GLM review workflow; and the `AGENTS.md`
  and `CLAUDE.md` agent briefs.
