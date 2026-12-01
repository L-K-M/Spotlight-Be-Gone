#!/usr/bin/env bash
# Builds "dist/Spotlight Be Gone.app" and reveals it in Finder on success.
# Incremental Release build by default; --debug builds Debug, --clean wipes
# .build/ and dist/ first, --run launches the result, and --install copies it to
# /Applications (quit a running copy first). The swiftpm kind wraps
# scripts/build-app.sh, which owns the swift build, the .app assembly and the
# ad-hoc signing.
#
# Usage: scripts/build.sh [--clean] [--debug] [--run] [--install] [--zip] [--dmg]
#                         [--no-reveal] | --check
# Shared engine: https://github.com/L-K-M/release-tool (this stub only sets config).
set -euo pipefail
export BUILD_APP_NAME="Spotlight Be Gone"
export BUILD_KIND="swiftpm"
export BUILD_SWIFTPM_ASSEMBLE="scripts/build-app.sh"
export BUILD_INVOKED_AS="scripts/build.sh"
BIN="${LKM_BUILD_BIN:-lkm-build}"
command -v "$BIN" >/dev/null 2>&1 || {
  echo "error: lkm-build not found — clone https://github.com/L-K-M/release-tool and run ./install.sh" >&2
  exit 1
}
exec "$BIN" "$@"
