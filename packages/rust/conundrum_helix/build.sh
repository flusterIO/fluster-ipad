#!/usr/bin/env bash
# Builds the Helix integration. Output is mirrored to build.log (next to this script).
#
#   ./build.sh check     fast: tests + type-check for macOS and iOS
#   ./build.sh package   release XCFramework + Swift package (ConundrumHelix/) via cargo-swift
set -uo pipefail
cd "$(dirname "$0")"
mode="${1:-package}"
export HELIX_DISABLE_AUTO_GRAMMAR_BUILD=1

# Fresh checkout: fetch Helix and apply our patch first.
if [ ! -d ../vendor/helix/.git ]; then
  bash ../../../scripts/helix/setup_helix.sh
fi

{
  echo "== $(date) — mode: $mode"
  set -e
  case "$mode" in
    check)
      bash ../../../scripts/helix/sync_conundrum_grammar.sh
      cargo test --lib
      cargo check --lib --target aarch64-apple-darwin
      cargo check --lib --target aarch64-apple-ios
      ;;
    package)
      bash ../../../scripts/helix/sync_conundrum_grammar.sh
      cargo swift package -y --release --xcframework-name HelixFFI
      # Xcode 27.1 can't find cargo-swift's FFI module maps; see the script.
      python3 ../../../scripts/build/fix_cargo_swift_package.py ConundrumHelix
      # Helix's runtime files (highlight queries, themes) ship as a resource of ConundrumEditor.
      runtime=../../swift/ConundrumEditor/Sources/ConundrumEditor/Resources/helix-runtime
      mkdir -p "$runtime/queries"
      cp -R ../vendor/helix/runtime/themes "$runtime/"
      cp -R ../vendor/helix/runtime/queries/bibtex "$runtime/queries/"
      cp ../vendor/helix/LICENSE "$runtime/LICENSE-helix"
      ;;
    *)
      echo "unknown mode: $mode (use check or package)"
      exit 2
      ;;
  esac
  echo "== BUILD SUCCEEDED"
} 2>&1 | tee build.log
exit "${PIPESTATUS[0]}"
