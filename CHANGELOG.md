# Changelog

All notable changes to Spotlight Be Gone are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The CPU page's subtitle says what the page shows instead of naming App Tamer.
- The size of a disk's Spotlight index is measured only when you choose
  **Measure**, so opening a volume page no longer scans the disk. A disk without
  an index directory shows 0 bytes without a scan.
- The result banner names the disk or service it is about. In the action log and
  under **Remembered drives** only the status symbol is coloured, so the text
  stays readable, and a rule that has not run yet shows a clock.
- A newly saved drive rule names Spotlight Be Gone as its app, so that Login
  Items in System Settings can list the rule under the app.
- The confirmation button no longer dims for a moment every 15 seconds while
  the background status check runs. A change confirmed during the check
  starts as soon as it finishes.
- The macOS administrator dialog for service and startup-disk changes says
  what it authorizes, such as "Spotlight Be Gone wants to turn off Spotlight
  indexing on “Macintosh HD”.", instead of "wants to change a system setting".
- In dark mode the CPU page header is printed on dark field paper instead of
  a bright cream card. Status dots use the theme's leaf and ochre instead of
  system blue and teal.

### Fixed

- Closing the window with the menu bar item shown no longer clears the CPU
  history.
- **Keep off…** appears only for the startup disk and disks mounted directly in
  /Volumes, like the checkbox when you turn indexing off. Neither is offered for
  a disk name with a tab or another control character, for which a rule was saved
  that the drive monitor could never apply.
- When a volume's status has to be read on its own, a report that names another
  disk, or none, no longer counts as that volume's indexing state.
- Entries restored from the saved action log showed the time the app was
  launched instead of when each change ran. They keep their own time now.
- When **Keep indexing off after restart or reconnect** was checked but turning
  indexing off failed or could not be confirmed, the drive was silently not
  remembered. The app now says so and how to remember it later.
- The window no longer re-renders every page on each 3-second CPU sample; only
  the views that show a sample observe them, and the diagnostic report is built
  when you copy it.
- The footer no longer flashes a spinner and disables **Refresh** during the
  background status check every 15 seconds. Progress shows for a refresh you
  start, and a refresh requested while a background check runs reads the
  system again once it finishes.
- Disabled action buttons, such as **Remove…** while indexing is on, now look
  disabled instead of keeping their full-strength label. The red confirmation
  button is reserved for removing or rebuilding an index and for unloading or
  disabling the Spotlight service; turning indexing or searches off on a disk
  is reversible and no longer uses it.
- An index size measured as administrator was lost as soon as you opened
  another page, and returning to the disk showed "Access required" again.
  Measurements are now kept for the session.
- A failed CPU sample no longer empties the CPU page. The last good figures stay,
  dimmed, with the error and the time they were taken, and the chart's axis ends
  at "last" instead of "now".
- Correcting the Mac's clock no longer distorts a CPU reading.
- The badge's **All clear** stamp is readable in dark mode.
- With only the menu bar item shown, Spotlight is measured every ten seconds, as
  Settings says. It was every twelve, and every three after a failed measurement.

### Added

- When indexing is on for more than one disk, the CPU page offers to turn it off
  on all of them, one after the other. The confirmation shows every command, each
  disk is verified and logged like a single change, and cancelling one request
  leaves the remaining disks as they are.
- Choosing a row in the CPU page's process breakdown lists the processes behind
  it with their PID and CPU, busiest first, and opens Activity Monitor.
- The menu bar item's menu charts the Spotlight Indexer's CPU over the last ten
  minutes. Dragging the item out of the menu bar turns the setting off and brings
  the window back, so the app does not keep running unseen.
- The CPU page's badge says **Be gone**, with the bug belly up, once indexing is
  off on every visible disk and the indexer is quiet.
- **Copy log** on the action log page puts every entry with its command, exit
  status and result on the clipboard as text.
- **Volume details** links to the Spotlight page in System Settings.
- Volume rows in the sidebar mark their indexing state with a filled dot (on),
  a ring (off) or a question mark (unknown), so the list scans at a glance. A
  row's tooltip shows a long volume name in full and a fixed page's shortcut.

## [1.3.0] - 2026-12-04

### Changed

- The result banner steps aside after eight seconds once a change was verified,
  requested or cancelled; a failed or unconfirmed change stays until dismissed.
  Opening the action log from the sidebar also clears the banner.
- On the CPU page, the volumes with indexing enabled are chips under the figures
  instead of a list at the bottom, so the process breakdown stays in view at the
  default window size.
- The process breakdown keeps a fixed order, Spotlight Indexer first and the
  rest by name, and shows each family's share of the tracked CPU as a bar,
  instead of re-sorting every sample.
- The package compiles in the Swift 6 language mode, so a data race is a build
  error for every target. Building from source now needs Swift 6.0 or later
  (Xcode 16); the app still runs on macOS 14 or later.
- CPU activity now reports the CPU time each process used since the previous
  sample, taken every three seconds. The earlier figures were `ps`'s decaying
  average over up to a minute, which flattened short spikes and lingered after
  indexing had stopped. The System service page shows the same reading instead
  of a second, differently averaged process query.

### Fixed

- The CPU chart's time axis shows ages ("−60 s", "now") instead of
  minute:second values that read as clock times, and its window grows with the
  first minute of history so a fresh chart is not mostly empty.
- Volumes report **Service off** instead of Unknown when `mdutil` answers
  "Spotlight server is disabled.", and the volume page points to System service
  instead of offering indexing changes that cannot apply.
- A disabled destructive button looks like any other disabled button instead of
  a dimmed red one, so an available action cannot be mistaken for it in Dark
  mode. The red label is lighter in Dark mode for legibility.
- The sidebar shows the bundled app icon instead of the system's generic
  stand-in when the executable is started outside LaunchServices, and sidebar
  titles stay on one line at the minimum window height when scroll bars are set
  to always show.
- When the service state or launch policy cannot be read, System service offers
  **Refresh** instead of a greyed-out change.
- A change that takes a moment to show, such as an index directory being
  removed, is checked again for up to three seconds before it is reported as
  unconfirmed.
- **Keep indexing off after restart or reconnect** is offered only for the
  startup disk and disks mounted directly in /Volumes. For other mounts it was
  checked by default, so turning indexing off ended with a rule that could not
  be saved.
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
- **Copy diagnostic report** at the top of the action log page puts the
  current read-only status on the clipboard as text for a bug report, without
  volume identifiers.
- A stamp on the CPU page's badge names the pest level of the latest sample
  (**All clear**, **Active** or **Infestation**), and the patch scurries while
  Spotlight is busy. Reduce Motion keeps it still.
- The sidebar and the open page refresh as soon as a disk is connected, removed
  or renamed, instead of waiting for the next periodic check.
- Sidebar rows highlight when the pointer is over them.
- **Help › Spotlight Be Gone Help** opens the README instead of reporting that
  help is unavailable.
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

Released as the tag `v1.2`.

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
