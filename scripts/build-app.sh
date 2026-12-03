#!/bin/bash
# Builds the SpotlightBeGone app, its askpass helper and its drive monitor
# with SwiftPM and assembles them into "dist/Spotlight Be Gone.app". The monitor
# is a signed app inside Contents/Helpers so macOS can identify it when
# authorizing access to removable drives. scripts/build.sh
# (the lkm-build stub) runs this script and adds --clean, --run, --install,
# --zip and --dmg; CI and release.yml run it directly with --universal.
#
# Usage: scripts/build-app.sh [--debug] [--universal]
#   --debug      Debug configuration (lkm-build passes it for scripts/build.sh
#                --debug); the binary keeps its symbols.
#   --universal  build for arm64 and x86_64 instead of the build Mac's
#                architecture only.
#
# Requires macOS 14 or later with Xcode or the Swift 5.9+ command line tools.
set -euo pipefail

configuration=release
architectures=()
for argument in "$@"; do
    case "$argument" in
        --debug) configuration=debug ;;
        --universal) architectures=(--arch arm64 --arch x86_64) ;;
        -h|--help)
            awk 'NR==1 && /^#!/ {next} /^#/ {sub(/^# ?/,""); print; next} {exit}' "$0"
            exit 0
            ;;
        *) echo "error: unknown argument '$argument' (see --help)" >&2; exit 2 ;;
    esac
done

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
destination="$project_dir/dist"
bundle_name="Spotlight Be Gone.app"
product="SpotlightBeGone"

# A multi-architecture build lands in a toolchain-specific directory, so ask
# SwiftPM for the bin path with the same arguments instead of guessing it.
swift_build=(/usr/bin/xcrun swift build --package-path "$project_dir" -c "$configuration"
    ${architectures[@]+"${architectures[@]}"})
# Build all three executable products with the same selected architectures.
"${swift_build[@]}"
binary_dir="$("${swift_build[@]}" --show-bin-path)"

/bin/mkdir -p "$destination"
staging="$(/usr/bin/mktemp -d "$destination/.build-app.XXXXXXXX")"
trap '/bin/rm -rf "$staging"' EXIT
app="$staging/$bundle_name"
monitor="$app/Contents/Helpers/Spotlight Drive Monitor.app"
monitor_executable="$monitor/Contents/MacOS/SpotlightDriveMonitor"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$monitor/Contents/MacOS" "$monitor/Contents/Resources"
/usr/bin/install -m 755 "$binary_dir/$product" "$app/Contents/MacOS/$product"
/usr/bin/install -m 755 "$binary_dir/SpotlightAuthorization" "$app/Contents/Helpers/SpotlightAuthorization"
/usr/bin/install -m 755 "$binary_dir/SpotlightDriveMonitor" "$monitor_executable"
if [[ "$configuration" == release ]]; then
    /usr/bin/strip -S -x "$app/Contents/MacOS/$product"
    /usr/bin/strip -S -x "$app/Contents/Helpers/SpotlightAuthorization"
    /usr/bin/strip -S -x "$monitor_executable"
fi
/usr/bin/codesign --force --sign - --timestamp=none --identifier ch.lkmc.SpotlightBeGone.authorization "$app/Contents/Helpers/SpotlightAuthorization"
/usr/bin/install -m 644 "$project_dir/Resources/Info.plist" "$app/Contents/Info.plist"
/usr/bin/install -m 644 "$project_dir/Resources/DriveMonitor-Info.plist" "$monitor/Contents/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
    value="$(/usr/bin/plutil -extract "$key" raw "$app/Contents/Info.plist")"
    /usr/bin/plutil -insert "$key" -string "$value" "$monitor/Contents/Info.plist"
done

/usr/bin/xcrun swift "$project_dir/scripts/generate-icon.swift" "$staging/AppIcon.iconset"
/usr/bin/iconutil -c icns "$staging/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
/usr/bin/install -m 644 "$app/Contents/Resources/AppIcon.icns" "$monitor/Contents/Resources/AppIcon.icns"
/usr/bin/codesign --force --sign - --timestamp=none "$monitor"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"

if [[ -e "$destination/$bundle_name" ]]; then
    /bin/mv "$destination/$bundle_name" "$staging/previous.app"
fi
/bin/mv "$app" "$destination/$bundle_name"
printf '%s\n' "$destination/$bundle_name"
