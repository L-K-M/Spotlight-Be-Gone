# AGENTS.md

Guidance for AI coding agents working in the **Spotlight Be Gone** repository.

## What Spotlight Be Gone is

Spotlight Be Gone is a native macOS app (macOS 14 or later) for watching
Spotlight's CPU use and controlling it: a live CPU table of the Spotlight
processes, per-volume indexing controls through `mdutil`, a measurement of
each disk's Spotlight index size, and controls for the
`com.apple.metadata.mds` launchd service through `launchctl`. Every change is
confirmed in the UI, showing the target and the exact command, and runs with
the least access that works: the user's own for indexing switches where
`mdutil` allows it, then `sudo` through the bundled askpass helper for disks,
or the macOS administrator prompt for the service. `README.md` is the
user-facing description of each action; keep it in step as behavior changes.

## Stack and layout

- Swift 6 language mode (tools 6.0+), SwiftUI, no third-party dependencies. The
  package manifest is `Package.swift`; there is no Xcode project.
- `Sources/SpotlightCore`: the logic behind the UI, unit tested.
  - `CommandRunner.swift`: runs read-only probes with a fixed `PATH` and C
    locale under a deadline (10 s by default; a probe that macOS holds, as on
    a removable disk, is killed and reported as timed out). `authorize` runs
    service actions through `osascript … with administrator privileges`;
    `authorizeDisk` runs disk actions as a direct child, first with the
    user's own access for indexing switches, then through `sudo` with the
    bundled askpass helper.
  - `Operations.swift`: the allowed actions, their `mdutil`/`launchctl`
    arguments, the shell guards that run inside the authorized process, and
    how an outcome is verified against a refreshed snapshot.
  - `IndexSize.swift`: measures the space a disk's index occupies, without
    privileges or through the same guarded `sudo` path.
  - `IndexingRules.swift` and `IndexingRuleProbe.swift`: one administrator-approved
    launchd job per selected filesystem UUID. Jobs use static system commands
    to check a pinned mount and apply only `mdutil -i off`. Their root-owned
    plists under `/Library/LaunchDaemons` are the source of saved preferences.
  - `DriveMonitorInstallation.swift`: verifies a private staged copy of the
    running app and its nested monitor before installing the shared helper.
  - `VolumeAccess.swift`: the disk the user picked in the macOS file panel,
    remembered for the session as a security-scoped URL (uses AppKit).
  - `Status.swift`: volume, indexing (one `mdutil -a -s` pass, with per-disk
    fallbacks), store and service probes and parsers.
  - `CPUSample.swift`: Spotlight process grouping and the CPU used between
    two `ps` process tables (`pid`, accumulated time, executable). `ps` is the
    only unprivileged source for the system daemons' CPU time.
  - `CPUHistory.swift`: the recent samples, and when a process table is too old
    to measure the next one against.
  - `SamplingSchedule.swift`: when the CPU is measured, with the window visible
    or in the background.
- `Sources/SpotlightDriveMonitor`: runs the fixed rule for one UUID. Its
  foreground mode requests removable-drive access for the console user.
- `Sources/SpotlightAuthorization`: the askpass helper `sudo` runs. It checks
  that it runs as the console user, shows the password or smart-card prompt,
  and answers `sudo` over its private pipe.
- `Sources/SpotlightBeGone`: the SwiftUI app (sidebar, volume, service, CPU
  and action views, the pest-control badge; `MenuBarItem` is the opt-in menu
  bar item, built with AppKit because SwiftUI's `MenuBarExtra` shrinks a chart
  in a menu to icon size;
  `AppModel` serializes refreshes and actions; `AppDelegate` owns the CPU
  monitor and runs it for the lifetime of the app).
- `Resources/Info.plist`: bundle metadata and the single version source.
- `scripts/build-app.sh`: builds the app and both helpers, assembles
  `dist/Spotlight Be Gone.app`, and ad-hoc signs the nested helpers before
  signing and verifying the outer bundle.
  `scripts/generate-icon.swift` draws the app icon with AppKit at build time;
  there is no committed icon master.
- `Tests/SpotlightCoreTests`: XCTest suites for the core.
- `Tests/SpotlightBeGoneTests`: tests for the app target (`@testable import
  SpotlightBeGone`), such as `AppModel`'s serialization. They may run the
  read-only status probes but must never run a mutating command; use requests
  that fail before any command runs. Point code under test at temporary files:
  a test must never read or write the real action log in Application Support.

## Commands

```sh
swift test                         # core and app tests
scripts/build.sh --no-reveal       # family build entry point (lkm-build engine)
scripts/build.sh --install         # …then copy the app to /Applications
scripts/build.sh --check           # print the resolved config; build nothing
scripts/build-app.sh [--debug] [--universal]  # the assemble step on its own
scripts/release.sh X.Y.Z           # bump the plist version + README marker, tag vX.Y.Z
```

`scripts/build.sh` is a thin stub over the shared `lkm-build` engine
(https://github.com/L-K-M/release-tool, installed with `./install.sh`). It runs
`scripts/build-app.sh` (with `--debug` for a Debug build) and adds `--clean`,
`--run`, `--install`, `--zip` and `--dmg`. `--install` replaces
`/Applications/Spotlight Be Gone.app`; it does not quit a running copy, so
quit the app first or relaunch it afterwards.

The version is single-sourced in `Resources/Info.plist`
(`CFBundleShortVersionString`). `scripts/release.sh X.Y.Z` keeps it and the
README version marker in step and tags `vX.Y.Z`; `--push` pushes the tag, and
`.github/workflows/release.yml` tests, builds the universal app, and publishes
`Spotlight-Be-Gone-vX.Y.Z-macos-universal.zip` and `.dmg`. The workflow
refuses a tag that does not match the plist version.

## Toolchain footguns

- Local builds target the build Mac's architecture. `--universal` builds arm64
  and x86_64, as CI and releases do. SwiftPM's output directory for a
  multi-architecture build differs between toolchains (`.build/apple/…` or
  `.build/out/…`), so `build-app.sh` asks `swift build --show-bin-path` with
  the same arguments instead of hard-coding it.
- `scripts/build.sh --clean` makes the engine run `killall -9 swift-frontend
  clang`, which kills every Swift and clang compile on the machine, including
  other agents' builds. On a shared Mac, remove `.build` and `dist` by hand.
- The engine reveals the result in Finder unless `--no-reveal` is passed, and
  `--run` launches the app. Pass `--no-reveal` in agent sessions.
- `PlistBuddy`, which the release engine uses to bump the version, may
  reindent `Resources/Info.plist`. That is expected.
- Disk authorization needs the packaged app: `authorizeDisk` looks for the
  helper in `Contents/Helpers`, so a binary started with `swift run` cannot
  authorize disk operations. Exercise those flows in a build from
  `scripts/build.sh`.

## Conventions and constraints

- The bundle identifier is `ch.lkmc.SpotlightBeGone`, and every reverse-DNS
  identifier of our own lives under `ch.lkmc`. `com.apple.metadata.mds` and the
  other `com.apple.*` names are Apple's service and process labels; leave them.
  CI and the release workflow assert the app's identifier and the helper's
  signing identifier (`ch.lkmc.SpotlightBeGone.authorization`) in the build.
- Never run the app's mutations on a development Mac to test a change. They
  alter system state for the whole machine: `mdutil -X` deletes an index, and
  `launchctl bootout` unloads Spotlight for every volume. Tests exercise
  argument construction, the read-only guards with fixtures, and the parsers.
- Keep the privilege boundary narrow. `OperationRequest`,
  `IndexSizeProbe`, and `IndexingRules` build privileged commands; user-controlled strings (volume
  paths, UUIDs) travel as positional arguments, never as shell source. The
  authorized shell re-checks the mount point and volume UUID, and the indexing
  state for remove and rebuild, because the selection can go stale while the
  password prompt is open. Add a test with every new action or guard.
- The confirmation dialog must show the command that will actually run, and
  an outcome is "Verified" only when a refreshed snapshot shows the requested
  state.
- Parsers stay tolerant: unknown `mdutil`, `launchctl` or `csrutil` output
  becomes an explicit unknown state, never a guessed one.

## Licensing

- Spotlight Be Gone's own code is the Unlicense (`LICENSE`); CI checks that
  `LICENSE` still is. The app bundles no third-party components today. Before
  adding a dependency or bundled asset, confirm its license allows
  redistribution and ship its notices in the app (see README § License).

## Mac checks on GitHub

GitHub has few Mac machines, so its Mac jobs run only for releases and when
started by hand: `gh workflow run ci.yml --ref <branch>`. On pull requests
they are skipped. After changing code that only a Mac can build, run the build
and the tests on a Mac before merging, or start the job by hand and wait for
it.

<!-- shared-rules:start -->

## Working practices

- Follow explicit task instructions over the default workflow below.
- Writing the code is not finishing the task. A task is finished when
  its changes are merged to main through a PR that passed CI and review,
  or when the user explicitly accepts a different end state.
- Start every task on current code. Fetch first, then cut the task
  branch from origin/main — never from a stale local branch or an old
  checkout. To continue existing work, rebase or merge the latest
  origin/main into it before editing. Never overwrite existing work to
  update.
- Resolve ambiguity before making consequential changes. State low-risk
  assumptions; ask when scope, safety, or expected behavior is unclear.
- Keep changes focused. Do not modify unrelated code, formatting, or comments.
- Prefer surgical edits over whole-file rewrites when the result is equivalent.
- Stage only intended files. Inspect the diff before committing.

## Communication

- Be concise, factual, and direct. Preserve necessary context and uncertainty.
- Avoid praise, motivational filler, emojis, and em dashes in new prose.
- Address the reader directly in user-facing copy.
- Report what was verified and what remains unverified. Never imply that an
  unavailable check passed.

## Code design

- Prefer early returns and shallow nesting. Separate logical blocks with
  blank lines.
- Use descriptive constants or enums for meaningful or repeated values.
  Use existing standard definitions for protocol/specification constants.
  Keep obvious, one-off values inline.
- Use enums for behavioral modes that would otherwise require ambiguous
  boolean arguments.
- Default members to private. Widen visibility only for required consumers,
  and review the change as an API design decision.
- Follow the repository's declared dependency boundaries. UI and controllers
  must use application services rather than directly accessing databases,
  subprocesses, sockets, or other low-level mechanisms.
- Encapsulate low-level mechanics behind domain-oriented interfaces.
- Reuse genuinely shared logic. Avoid speculative abstractions and layers
  that only forward calls.
- Prefer pure functions for business rules and immutable data where practical.
  Isolate side effects; document non-obvious state ownership or synchronization.
- Explain non-obvious intent, constraints, and tradeoffs in comments.
  Do not narrate obvious code. Add examples or diagrams when they clarify it.

## Validation and errors

- Validate untrusted input at entry points. Where practical, represent valid
  states in types and enforce persistent invariants in database schemas.
- Represent absence and failure explicitly.
- Use assertions for internal programming invariants, not external-input
  validation or required runtime error handling.
- Prefer explicit, actionable errors over silent failure or undocumented
  fallback. Document intentional recovery behavior.
- Never report a skipped or failed operation as successful.

## Bug fixes

1. Identify the root cause and define an observable success criterion.
2. Add a regression test and observe the relevant failure before fixing it.
3. Implement the fix and observe the test passing.
4. Check surrounding behavior for regressions and architectural consistency.

If an automated regression test is impractical, document the reproduction
and verification procedure. State any inability to reproduce the failure.

## Verification

- Run relevant tests and lint after changes.
- Choose coverage by affected behavior and risk, not patch size.
- Use integration or end-to-end tests for critical workflows and boundaries;
  test isolated business rules at the lowest effective level.
- Run broader suites for cross-cutting or high-risk changes, and the full
  required release checks before releasing.
- Validate the requested command, options, platform, and configuration.
  Unrelated green CI is not proof that the reported problem is fixed.
- Recheck after the final edit. Distinguish local checks from CI results.

## Commit messages

- Use a capitalized, imperative subject without a final period.
- Target 50 characters; never exceed 72.
- Separate the subject and body with one blank line.
- Wrap body text at 72 characters.
- Explain what changed and why. Leave implementation mechanics to the code.

## Implementation and review

Unless explicitly instructed otherwise:

1. Work on a focused branch cut from the latest origin/main and open a PR
   against main before reporting the task as done.
2. Inspect CI results and completed review feedback for the latest commit.
   A successful reviewer job does not mean the review found no problems.
3. Address important findings or explain why they do not apply. Handle minor
   findings according to the stopping rules below.
4. Evaluate each fix in the surrounding project, add regression coverage,
   and rerun affected checks before pushing.
5. Repeat until a stopping criterion is met.
6. Merge without asking again once the stopping criterion is met, required
   checks pass on the latest commit, and no unresolved blockers or required
   human review requests remain.

### Reviewer context limits

The automated PR reviewer does not see the user's original prompt or
conversation. It may suggest changes that go against or beyond what the
user asked for. Do not implement such suggestions. Note each conflict and
report it to the user at the end of the thread.

### Automated review stopping rules

Judge findings by verified impact, not the reviewer's severity label.
Important findings concern correctness, security, data loss, broken builds,
or materially degraded behavior/performance.

Track completed review rounds and consecutive rounds without important
findings. Reruns of the same revision and integration failures do not count.

- No applicable actionable feedback: finish immediately.
- First minor-only round: optionally fix worthwhile, low-risk findings.
  Do not manufacture another push merely to obtain another review.
- Two consecutive rounds without important findings: stop responding to
  automated nitpicks, even if actionable minor suggestions remain.
  Defer worthwhile leftovers rather than continuing the cycle.
- A confirmed important finding resets the minor-only streak. Address it
  and verify the fix before continuing.

After ten completed rounds, enter stabilization:

- Stop optional cleanup, refactoring, and nitpick fixes.
- One completed review without confirmed important findings is sufficient
  to finish, even if minor suggestions remain.
- Continue only for confirmed important defects. If resolving them stalls,
  report the blockers rather than continuing indefinitely.

These limits end optional automated-feedback work. They do not waive
confirmed blockers, unresolved human review requests, or required checks.

### Reviewer integration failures

After two consecutive reviewer-integration failures, stop and report the
review gap. Do not treat failures as approval. An explicit user instruction
may waive review; report that waiver rather than claiming review passed.

## Ending a task

- A task ends with its changes merged to main — not with code written,
  and not with a PR merely opened. An open PR is work in progress:
  monitor CI on the latest commit, address review findings per the
  stopping rules, and merge once the criteria are met.
- Never finish with uncommitted changes or unpushed commits in the
  worktree. Commit, push, and open or update the PR first.
- If a step is impossible (missing push access, CI failure, reviewer
  outage), report the exact blocker instead. Never present unreviewed or
  unmerged work as finished.
- Before finishing, confirm: the requested behavior is implemented
  without unrelated changes; relevant checks pass on the latest code;
  important review findings are addressed or rejected with reasons;
  deferred suggestions, remaining risks, and validation gaps are
  disclosed.
- The final response states where the work stands: branch, PR, CI
  status, review rounds completed, and whether it is merged.

<!-- shared-rules:end -->
