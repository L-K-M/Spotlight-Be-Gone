#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
destination="$project_dir/dist"
bundle_name="Spotlight Be Gone.app"
product="SpotlightBeGone"

/usr/bin/xcrun swift build --package-path "$project_dir" -c release
binary_dir="$(/usr/bin/xcrun swift build --package-path "$project_dir" -c release --show-bin-path)"

/bin/mkdir -p "$destination"
staging="$(/usr/bin/mktemp -d "$destination/.build-app.XXXXXXXX")"
trap '/bin/rm -rf "$staging"' EXIT
app="$staging/$bundle_name"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
/usr/bin/install -m 755 "$binary_dir/$product" "$app/Contents/MacOS/$product"
/usr/bin/strip -S -x "$app/Contents/MacOS/$product"
/usr/bin/install -m 755 "$binary_dir/SpotlightAuthorization" "$app/Contents/Helpers/SpotlightAuthorization"
/usr/bin/strip -S -x "$app/Contents/Helpers/SpotlightAuthorization"
/usr/bin/codesign --force --sign - --timestamp=none --identifier app.spotlightbegone.authorization "$app/Contents/Helpers/SpotlightAuthorization"
/usr/bin/install -m 644 "$project_dir/Resources/Info.plist" "$app/Contents/Info.plist"

/usr/bin/xcrun swift "$project_dir/scripts/generate-icon.swift" "$staging/AppIcon.iconset"
/usr/bin/iconutil -c icns "$staging/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"

if [[ -e "$destination/$bundle_name" ]]; then
    /bin/mv "$destination/$bundle_name" "$staging/previous.app"
fi
/bin/mv "$app" "$destination/$bundle_name"
printf '%s\n' "$destination/$bundle_name"
