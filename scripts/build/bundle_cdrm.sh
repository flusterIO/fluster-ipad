#!/usr/bin/env bash
# Builds the Conundrum CLI (`cdrm`) for the Mac app to bundle, at apps/fluster_desktop/Helpers/cdrm.
#
# Fluster is sandboxed, and a sandboxed app may only run programs inside its own bundle, so the
# server Fluster starts (`cdrm run-server`) has to ship inside Fluster.app. Xcode's
# "Embed Conundrum CLI" build phase copies this file into Fluster.app/Contents/MacOS and re-signs it
# with the app's identity, keeping the entitlements signed here (app-sandbox + inherit, so it runs
# inside Fluster's sandbox as a child process).
#
# Usage: bundle_cdrm.sh [release|debug] [--force]   (default: release)
#   Skips the build when Helpers/cdrm already exists, unless --force is passed.
set -euo pipefail

FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$(cd "$FLUSTER_IOS_ROOT/../../rust/projects/conundrum" 2>/dev/null && pwd)}"
profile="release"
force=0
for arg in "$@"; do
  case "$arg" in
    release|debug) profile="$arg" ;;
    --force) force=1 ;;
    *) echo "Unknown option: $arg (usage: bundle_cdrm.sh [release|debug] [--force])" >&2; exit 2 ;;
  esac
done
target="aarch64-apple-darwin"
helpers="$FLUSTER_IOS_ROOT/apps/fluster_desktop/Helpers"
entitlements="$FLUSTER_IOS_ROOT/apps/fluster_desktop/cdrm.entitlements"

built="$CONUNDRUM_MONOREPO_ROOT/target/$target/$profile/cdrm"

if [ "$force" = 1 ] || { [ ! -x "$helpers/cdrm" ] && [ ! -x "$built" ]; }; then
  echo "==> Building cdrm ($profile, $target)"
  cd "$CONUNDRUM_MONOREPO_ROOT"
  # Match the app's deployment target so the linker doesn't warn about newer objects.
  export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-27.0}"
  # No `tui` feature: the app only runs `cdrm run-server`.
  if [ "$profile" = "release" ]; then
    cargo build --release -p conundrum_cli --bin cdrm --no-default-features --target "$target"
  else
    cargo build -p conundrum_cli --bin cdrm --no-default-features --target "$target"
  fi
fi

mkdir -p "$helpers"
if [ "$force" = 1 ] || [ ! -x "$helpers/cdrm" ]; then
  # Fresh build, or a build that finished but never got copied (e.g. an interrupted script).
  cp "$built" "$helpers/cdrm"
else
  echo "==> cdrm is already built at $helpers/cdrm; not rebuilding (pass --rebuild-cdrm to rebuild)"
fi

# Always (re)sign: it's quick, and makes sure the entitlements are there even if the file was
# copied in some other way. Ad hoc signature carrying the entitlements; Xcode re-signs with the
# real identity on copy.
codesign --force --sign - --options runtime --entitlements "$entitlements" "$helpers/cdrm"
echo "==> $helpers/cdrm ($(du -h "$helpers/cdrm" | cut -f1))"
