#!/usr/bin/env bash
# Installs what packages/rust/conundrum_helix (Helix, ConundrumEditor's vim mode) needs to build:
#
#   1. The Apple Rust targets cargo-swift builds for.
#   2. cargo-swift.
#   3. packages/rust/vendor/helix: Helix at HELIX_TAG with conundrum_helix's patch applied.
#
# --vendor-only does step 3 alone. Cargo needs the vendored Helix to resolve the workspace even
# when conundrum_helix isn't being built (e.g. publishing crates on Linux in CI).
#
# Safe to run repeatedly: anything already in place is left alone.
set -euo pipefail

HELIX_TAG="25.07"
HELIX_REPO="https://github.com/helix-editor/helix.git"
CARGO_SWIFT_VERSION="0.9.0"

root="$(cd "$(dirname "$0")/../.." && pwd)"
vendor="$root/packages/rust/vendor"
helix="$vendor/helix"
patch="$root/packages/rust/conundrum_helix/patches/helix-$HELIX_TAG-embedded.patch"

vendor_only=false
[ "${1:-}" = "--vendor-only" ] && vendor_only=true

if ! $vendor_only; then
  echo "==> Rust targets"
  rustup target add \
    aarch64-apple-darwin x86_64-apple-darwin \
    aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios

  echo "==> cargo-swift"
  if ! cargo swift --version >/dev/null 2>&1; then
    cargo install cargo-swift --version "$CARGO_SWIFT_VERSION" --locked
  else
    cargo swift --version
  fi
fi

echo "==> Helix $HELIX_TAG"
mkdir -p "$vendor"
if [ ! -d "$helix/.git" ]; then
  git clone --branch "$HELIX_TAG" --depth 1 "$HELIX_REPO" "$helix"
fi

if git -C "$helix" apply --reverse --check "$patch" >/dev/null 2>&1; then
  echo "    patch already applied"
elif git -C "$helix" apply --check "$patch" >/dev/null 2>&1; then
  git -C "$helix" apply "$patch"
  echo "    patch applied"
else
  echo "error: $patch doesn't apply to $helix." >&2
  echo "       If you've edited the vendored Helix, save your changes with scripts/helix/save_helix_patch.sh," >&2
  echo "       or delete packages/rust/vendor/helix to start from a clean $HELIX_TAG checkout." >&2
  exit 1
fi

echo "==> Done"
