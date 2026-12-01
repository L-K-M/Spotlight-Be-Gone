#!/usr/bin/env bash
# Cuts a release: bumps CFBundleShortVersionString in Resources/Info.plist plus the
# README version marker, commits, tags "v<version>", and with --push pushes
# branch + tag, which triggers .github/workflows/release.yml to test, build the
# universal app, package it (.zip + .dmg), and publish the GitHub Release. The
# workflow derives the version from the tag and refuses a tag that does not
# match the plist, so always tag through this script.
#
# Usage: scripts/release.sh [X.Y.Z] [--push]
# Shared engine: https://github.com/L-K-M/release-tool (this stub only sets config).
set -euo pipefail
export RELEASE_APP_NAME="Spotlight Be Gone"
export RELEASE_KIND="plist"
export RELEASE_PLIST="Resources/Info.plist"
export RELEASE_CI_NOTE="CI (release.yml) will now test, build the universal app, package (.zip + .dmg), and publish the GitHub Release for the tag."
export RELEASE_INVOKED_AS="scripts/release.sh"
BIN="${LKM_RELEASE_BIN:-lkm-release}"
command -v "$BIN" >/dev/null 2>&1 || {
  echo "error: lkm-release not found — clone https://github.com/L-K-M/release-tool and run ./install.sh" >&2
  exit 1
}
exec "$BIN" "$@"
