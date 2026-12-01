# Spotlight Be Gone

A native Mac utility for checking Spotlight CPU use, controlling indexing on individual local volumes, and managing the system metadata service.

## Open the app

The included app is built for Apple silicon. Double-click **dist/Spotlight Be Gone.app** in Finder. The app reads system status on launch. Each change has a confirmation that shows the target and command, followed by macOS administrator authorization when required.

To build from source on macOS 14 or later with Xcode or the Swift 5.9+ command line tools installed, run these commands.

```sh
./scripts/build-app.sh
swift test
```

The script produces a locally signed app for the build Mac’s architecture. The app can be moved into Applications.

## Follow a CPU spike

**CPU activity** samples macOS process CPU estimates every three seconds while the window is open. **Spotlight Indexer** sums Apple's `mdworker`, `mdworker32`, and `mdworker_shared` processes, matching App Tamer's worker grouping. The table lists other tracked processes, including `mds`, `mds_stores`, `corespotlightd`, and Spotlight knowledge workers. The readings use one CPU core as 100%. Different sampling intervals can give different readings. The enabled-volume list identifies where indexing is allowed. Process CPU readings apply across the Mac.

## Volume controls

Choose a disk in the sidebar to see its indexing policy and whether its Spotlight index directory exists. On the startup disk, the app addresses the writable Data volume. The app checks the volume UUID and mount point before running a change. Hidden system mounts and network shares are outside the volume list.

| Action | Command | Effect |
| --- | --- | --- |
| Turn off indexing | `mdutil -i off` | Stop indexing the selected volume. An existing index can remain on disk. |
| Disable searches | `mdutil -d` | Disable Spotlight searches on the selected volume. |
| Remove index | `mdutil -X` | Delete the volume’s index directory. The app checks that indexing is off first. macOS may recreate it after a restart, remount, or later indexing request. |
| Turn on indexing | `mdutil -i on` | Restore indexing and search. |
| Rebuild index | `mdutil -E` | Ask macOS to erase and rebuild the index on an enabled volume. Rebuilding can generate substantial CPU and disk activity. |

A directory marked **Present** can belong to a disabled volume. **Unknown** means the app could not determine that state. Disabling indexing can reduce search results in Finder and apps that rely on the index.

If macOS reports **could not resolve path**, check that the disk is still mounted. **View recovery steps** in the action log offers a checked command to copy into Terminal. Terminal can request removable-volume access in your login session. After the command finishes, use **Refresh** to see the disk’s current state.

## System service

**System service** shows whether `com.apple.metadata.mds` is registered and running, its persistent launch policy, and System Integrity Protection status. **Unload** and **Load** control the current registration using `launchctl bootout` and `bootstrap`. **Disable** and **Enable** change the persistent launch policy. To restore a disabled and unloaded service, enable its launch policy, load it, and then turn indexing on for the volumes you want.

macOS can reject changes to this protected service even after authorization. The app records the command output and refreshes the observed state after each action. **Rebuild requested** records acceptance of the command. **Verified** indicates that the post-action check saw the requested state. If macOS explicitly refuses an unload because SIP is enabled, the log explains the refusal and the app disables further unload attempts for that session while SIP remains enabled. Per-volume indexing controls remain available. The action log lasts for the current app session.

## References

Command behavior was checked against the installed `man mdutil` and `man launchctl` on macOS 27.2.1. Apple's guides describe Spotlight Privacy, rebuilding, and the restrictions enforced by SIP. [Spotlight Privacy](https://support.apple.com/guide/mac-help/mchl1bb43b84/mac) · [Rebuild the Spotlight index](https://support.apple.com/en-us/102321) · [System Integrity Protection](https://support.apple.com/guide/security/secb7ea06b49/web)

App Tamer documents its grouped Spotlight reading and per-core CPU scale. [Spotlight grouping](https://www.stclairsoft.com/blog/2019/06/24/app-tamer-2-4-6-supports-catalina-fixes-management-of-spotlight-indexing/) · [CPU percentages](https://stclairsoft.com/AppTamer/faq.html)
