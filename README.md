# Spotlight Be Gone

> [!IMPORTANT]
> LLM disclosure: This codebase was written with substantial help from large language models: AI coding agents working from the [`AGENTS.md`](AGENTS.md) brief in this repo.

**Latest release:** v<!-- version -->1.3.0<!-- /version --> · [Download](https://github.com/L-K-M/Spotlight-Be-Gone/releases/latest)

A native Mac utility for checking Spotlight CPU use, controlling indexing on individual local volumes, and managing the system metadata service.

## Open the app

Download the zip or disk image from the [latest release](https://github.com/L-K-M/Spotlight-Be-Gone/releases/latest) and move **Spotlight Be Gone.app** into Applications. It runs on Apple silicon and Intel Macs with macOS 14 or later. The app is not notarized, so macOS blocks its first launch: on macOS 15 or later, try to open it once, then click **Open Anyway** in **System Settings › Privacy & Security**; on macOS 14, Control-click the app and choose **Open**.

The app reads system status on launch and reopens on the page you last used. ⌘1 to ⌘4 switch between CPU activity, System service, Remembered drives and the Action log, and ⌘R refreshes the status. Each change has a confirmation that shows the target and command, followed by macOS administrator authorization when required.

## Build from source

Use macOS 14 or later with Xcode 16 or the Swift 6.0+ command line tools. The package compiles in the Swift 6 language mode, so a data race is a build error.

```sh
scripts/build.sh            # build dist/Spotlight Be Gone.app and show it in Finder
scripts/build.sh --install  # also copy it to /Applications (add --run to launch it)
swift test                  # run the tests
```

`scripts/build.sh` uses the shared `lkm-build` engine: clone [release-tool](https://github.com/L-K-M/release-tool) and run `./install.sh` once. Without it, `scripts/build-app.sh` builds the same app. Local builds are ad-hoc signed for the build Mac's architecture; `scripts/build-app.sh --universal` builds for Apple silicon and Intel, as the release workflow does.

## Follow a CPU spike

**CPU activity** measures how much CPU time each Spotlight process used since the previous sample, every three seconds while the window is open, or every ten seconds in the background when the menu bar item is shown. Each reading is the change in a process's accumulated CPU time, as in Activity Monitor's CPU column, not `ps`'s average over the past minute, so a spike appears while it happens and ends when it ends. A process that started during a sample counts all of its time so far. **Spotlight Indexer** sums Apple's `mdworker`, `mdworker32`, and `mdworker_shared` processes, matching App Tamer's worker grouping. The table lists other tracked processes, including `mds`, `mds_stores`, `corespotlightd`, and Spotlight knowledge workers. Choose a row to see its processes with their PIDs, busiest first, and to open Activity Monitor. The readings use one CPU core as 100%. The volume chips identify where indexing is allowed; choose one to manage its indexing. Process CPU readings apply across the Mac.

A stamp on the badge names the pest level of the latest sample: **All clear** below 1 % Spotlight Indexer CPU, **Active** from 1 %, and **Infestation** from 25 %. The patch scurries while the level is above All clear; Reduce Motion keeps it still. When the indexer is quiet and indexing is off on every visible disk, the stamp says **Be gone** and the bug lies belly up.

If a sample fails, the page keeps the last good figures, dimmed, with the error and the time they were taken.

## Menu bar

Choose **Settings › Show Spotlight CPU in the menu bar** (⌘,) to add a menu bar item with the current Spotlight Indexer CPU. Its menu charts the last ten minutes above the number of workers and the tracked total, opens the app or its settings, and quits it. While the item is shown, Spotlight Be Gone keeps running after its window is closed and measures Spotlight every ten seconds in the background, so the chart picks up where it left off when the window returns. Disk and service changes stay in the app with their confirmations. The item is off by default, and closing the window quits the app as before. Dragging the item out of the menu bar with ⌘ held turns it off and brings the window back.

## Volume controls

Choose a disk in the sidebar to see its indexing policy and whether its Spotlight index directory exists. On the startup disk, the app addresses the writable Data volume and checks both the legacy index location and the newer BootVolume store. The app checks the volume UUID and mount point before running a change. Hidden system mounts and network shares are outside the volume list.
The list updates as soon as a disk is connected, removed or renamed.

| Action | Command | Effect |
| --- | --- | --- |
| Turn off indexing | `mdutil -i off` | Stop indexing the selected volume. An existing index can remain on disk. |
| Disable searches | `mdutil -d` | Disable Spotlight searches on the selected volume. |
| Remove index | `mdutil -X` | Delete the volume’s index directory. The app checks that indexing is off first. macOS may recreate it after a restart, remount, or later indexing request. |
| Turn on indexing | `mdutil -i on` | Restore indexing and search. |
| Rebuild index | `mdutil -E` | Ask macOS to erase and rebuild the index on an enabled volume. Rebuilding can generate substantial CPU and disk activity. |

When indexing is on for more than one disk, **Turn off indexing on … disks…** on the **CPU activity** page changes them one after the other. The confirmation lists the command for each disk, and every disk goes through the same checks, authorization and log entry as a single change. Cancelling one request leaves the remaining disks as they are.

While the metadata service is unloaded, every volume shows **Service off** instead of a policy; load the service under **System service** before changing indexing on a disk. A directory marked **Present** can belong to a disabled volume. **Unknown** means the app could not determine that state. Disabling indexing can reduce search results in Finder and apps that rely on the index.

For a non-startup volume, confirm the action and choose the disk in the macOS file panel. The app remembers that selection for the session. Indexing switches run with your account’s existing access first. If the disk requires an administrator, the app’s secure dialog shows the password or smart-card challenge from the Mac’s installed `sudo`. The bundled askpass helper runs as your login user and sends your response directly to `sudo` through its private pipe. Disk changes use the logged-in administrator account and are verified against the refreshed Spotlight policy. If macOS has denied removable-storage access to the app, review its entry in **System Settings → Privacy & Security → Files & Folders**.

Under **Remove index**, choose **Measure** to see the space allocated to the selected disk’s Spotlight index. The app does not scan a disk until you ask, and the removal confirmation shows the measurement if there is one. A measurement, including one made as administrator, is kept for the session until you refresh it or remove or rebuild the index. Use **Refresh index size** to measure again. If macOS restricts a directory, **Measure as administrator** requests permission for that read. For a macOS privacy restriction, **Open Full Disk Access** opens the app’s privacy settings. Refresh the size after changing access. Incomplete scans show their status. The measurement uses disk blocks, so APFS snapshots or shared blocks can affect the space ultimately recovered.

## Remembered drives

Leave **Keep indexing off after restart or reconnect** checked when you turn indexing off. The option is offered for the startup disk and for disks mounted directly in **/Volumes**, the only places the monitor can find a disk again. The app saves the rule only after the refreshed status shows indexing off; if it cannot confirm that, it says the drive was not remembered. For a drive with indexing already off, choose **Keep off…**. Administrator approval installs one launchd rule per selected filesystem UUID under `/Library/LaunchDaemons` and a shared, root-owned **Spotlight Drive Monitor** at `/Library/PrivilegedHelperTools/ch.lkmc.SpotlightBeGone.DriveMonitor.app`.

macOS schedules the monitor at startup, on mounts, and every minute while the Mac is awake, even with Spotlight Be Gone closed. The monitor checks the mounted disk’s UUID and indexing state before turning indexing off. A rename preserves the rule. If multiple mounted disks share the same UUID, the monitor reports the conflict and waits.

**Remembered drives** lists connected and disconnected disks, each rule’s registration, and any reported failure from its last run. Check the volume’s **Indexing** status for its current policy. If a background item requires approval, use **Open Login Items…**. Choose **Forget…** to remove a rule, including while its drive is unplugged. Removing the final rule also removes the shared monitor. To restore indexing, choose **Turn on indexing** on the connected volume. The app removes its rule before enabling indexing.

### Access to removable drives

A removable disk may need separate privacy approval for **Spotlight Drive Monitor**. In **Remembered drives**, choose **Request drive access…** while the disk is connected. The monitor opens in your login session and checks that disk. You can review the decision under **System Settings › Privacy & Security › Files & Folders**. macOS applies this permission per user. Check the next background run in **Remembered drives** to see whether the system daemon can also read the disk. [Apple’s file-permission guidance](https://developer.apple.com/forums/thread/678819)

If macOS still denies the background check, expand **If removable-drive access still fails**. Choose **Show monitor in Finder** and **Open Full Disk Access…** if you want to add the installed **Spotlight Drive Monitor** to that setting. This grants the helper broad, system-wide file access. You can also forget the rule and use the app’s per-volume controls when needed.

## System service

**System service** shows whether `com.apple.metadata.mds` is registered and running, its persistent launch policy, and System Integrity Protection status. **Unload** and **Load** control the current registration using `launchctl bootout` and `bootstrap`. **Disable** and **Enable** change the persistent launch policy. To restore a disabled and unloaded service, enable its launch policy, load it, and then turn indexing on for the volumes you want.

macOS can reject changes to this protected service even after authorization. The app records the command output and refreshes the observed state after each action. **Rebuild requested** records acceptance of the command. **Verified** indicates that the post-action check saw the requested state; the check repeats for up to three seconds before a change is reported as **Change unconfirmed**, since macOS can take a moment to apply it. If macOS explicitly refuses an unload because SIP is enabled, the log explains the refusal and the app disables further unload attempts for that session while SIP remains enabled. Per-volume indexing controls remain available. The action log keeps the last 200 changes in `~/Library/Application Support/Spotlight Be Gone/Action Log.json`, so it survives a relaunch. The file stores the volume names and paths of those changes and nothing else; delete it to clear the log.

**Copy log** on the **Action log** page puts every entry with its command, exit status and result on the clipboard.

**Copy diagnostic report** at the top of the **Action log** page puts the current read-only status on the clipboard as text for a bug report: the app and macOS versions, the service state, the latest CPU sample, each volume's name, path and indexing policy, and the remembered drives. Volume identifiers are not included.

## References

Command behavior was checked against the installed `man mdutil` and `man launchctl` on macOS 27.2.1. Apple's guides describe Spotlight Privacy, rebuilding, and the restrictions enforced by SIP. [Spotlight Privacy](https://support.apple.com/guide/mac-help/mchl1bb43b84/mac) · [Rebuild the Spotlight index](https://support.apple.com/en-us/102321) · [System Integrity Protection](https://support.apple.com/guide/security/secb7ea06b49/web)

App Tamer documents its grouped Spotlight reading and per-core CPU scale. [Spotlight grouping](https://www.stclairsoft.com/blog/2019/06/24/app-tamer-2-4-6-supports-catalina-fixes-management-of-spotlight-indexing/) · [CPU percentages](https://stclairsoft.com/AppTamer/faq.html)

## License

Spotlight Be Gone's own code is released under the [Unlicense](LICENSE). The app bundles no third-party components: it has no Swift package dependencies and links only the system frameworks, so no third-party notices ship inside it. A future dependency or bundled asset must add its license and notices before release.
