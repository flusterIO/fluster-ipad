#!/usr/bin/env bash
# Builds everything the iPad app needs, in dependency order:
#   1. Generate cross-language types from the Rust source (typeshare + cleanup via `turbo docgen`)
#   2. Conundrum embedded TS/CSS (consumed by the Rust crate)
#   3. Rust -> Swift (cargo swift, iOS targets)
#   4. Shared TS packages + wasm, which import the generated types
#   5. iPad webviews
set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# Conundrum lives in its own repository, by default next to this one.
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$(cd "$FLUSTER_IOS_ROOT/../../rust/projects/conundrum" 2>/dev/null && pwd)}"
if [ -z "$CONUNDRUM_MONOREPO_ROOT" ] || [ ! -d "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum" ]; then
  echo "Couldn't find the Conundrum repository. Set CONUNDRUM_MONOREPO_ROOT to its path." >&2
  exit 1
fi

# Frees disk space by deleting a Cargo workspace's build files (target/) once nothing later in
# this script needs them.
clean_cargo() {
  echo "==> Cleaning Cargo build files in $1"
  (cd "$1" && cargo clean)
}


# 1. Clean the repos to clear up space, but don't docgen because that almost doubles the build time in development.
cd "$CONUNDRUM_MONOREPO_ROOT"
just clean_both_repos

# 2. Conundrum web assets that the Rust crate embeds.
cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
pnpm build:ts
pnpm build:scss
pnpm copy:katexcss
pnpm copy:scss_input

# 3. Rust -> Swift (this compiles the conundrum crate for iOS).
cd "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift"
pnpm build:ipadSwift
# Xcode 27.1 can't find cargo-swift's FFI module maps; see the script.
python3 "$FLUSTER_IOS_ROOT/scripts/build/fix_cargo_swift_package.py" "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift/ConundrumSwift"

# Conundrum's Rust for Swift is built; free its build files before building Fluster's.
clean_cargo "$CONUNDRUM_MONOREPO_ROOT"

# Helix (ConundrumEditor vim mode): vendored Helix + patch, bib snippets, Rust -> Swift (release).
bash "$FLUSTER_IOS_ROOT/scripts/helix/setup_helix.sh"
node "$FLUSTER_IOS_ROOT/packages/rust/conundrum_helix/scripts/generate_bibtex_snippets.mjs"
"$FLUSTER_IOS_ROOT/packages/rust/conundrum_helix/build.sh" package

# Bibliography (citations, CSL): Rust -> Swift (release). FlusterData depends on it, so it has to
# be rebuilt whenever the toolchain or Xcode changes, not only when its Rust changes.
cd "$FLUSTER_IOS_ROOT/packages/rust/fluster_bibliography"
cargo swift package -y --release --xcframework-name FlusterBib
python3 "$FLUSTER_IOS_ROOT/scripts/build/fix_cargo_swift_package.py" "$FLUSTER_IOS_ROOT/packages/rust/fluster_bibliography/FlusterBibliography"
clean_cargo "$FLUSTER_IOS_ROOT"

# 4. TS packages + wasm that depend on the generated types.
cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm build:ipad
cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/wasm/conundrum_wasm"
pnpm build
clean_cargo "$CONUNDRUM_MONOREPO_ROOT"

cd "$FLUSTER_IOS_ROOT/packages/typescript/codemirror-lang-bib"
pnpm build:scss
pnpm build:ts
pnpm build:scss

cd "$FLUSTER_IOS_ROOT/packages/webview_utils"
pnpm build:ts
pnpm build:tailwind

# 5. Webviews.
cd "$FLUSTER_IOS_ROOT"
WIREIT_PARALLEL=5 pnpm build:webviewsIpad
