set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# Conundrum lives in its own repository, by default next to this one.
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$(cd "$FLUSTER_IOS_ROOT/../../rust/projects/conundrum" 2>/dev/null && pwd)}"
if [ -z "$CONUNDRUM_MONOREPO_ROOT" ] || [ ! -d "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum" ]; then
  echo "Couldn't find the Conundrum repository. Set CONUNDRUM_MONOREPO_ROOT to its path." >&2
  exit 1
fi

# Flags:
#   --rebuild-cdrm   rebuild the bundled Conundrum CLI even if apps/fluster_desktop/Helpers/cdrm exists
REBUILD_CDRM=0
for arg in "$@"; do
  case "$arg" in
    --rebuild-cdrm) REBUILD_CDRM=1 ;;
    *) echo "Unknown option: $arg (supported: --rebuild-cdrm)" >&2; exit 2 ;;
  esac
done

# Frees disk space by deleting a Cargo workspace's build files (target/) once nothing later in
# this script needs them.
clean_cargo() {
  echo "==> Cleaning Cargo build files in $1"
  (cd "$1" && cargo clean)
}

echo $CONUNDRUM_MONOREPO_ROOT


# 1. Clean the repos to clear up space, but don't docgen because that almost doubles the build time in development.
cd "$CONUNDRUM_MONOREPO_ROOT"
just clean_both_repos


cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
pnpm build:ts
pnpm build:scss
pnpm copy:katexcss
pnpm copy:scss_input

cd "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift"
pnpm build:macSwift
pnpm copy:extraSwift
# Xcode 27.1 can't find cargo-swift's FFI module maps; see the script.
python3 "$FLUSTER_IOS_ROOT/scripts/build/fix_cargo_swift_package.py" "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift/ConundrumSwift"

# Conundrum CLI bundled in the Mac app, which runs it as the local server (`cdrm run-server`).
# Skipped when it's already built, unless --rebuild-cdrm is passed.
if [ "$REBUILD_CDRM" = 1 ]; then
  bash "$FLUSTER_IOS_ROOT/scripts/build/bundle_cdrm.sh" release --force
else
  bash "$FLUSTER_IOS_ROOT/scripts/build/bundle_cdrm.sh" release
fi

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

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm build:mac

cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/wasm/conundrum_wasm"
pnpm build
clean_cargo "$CONUNDRUM_MONOREPO_ROOT"

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts/"
pnpm copy:globalCSS


cd "$FLUSTER_IOS_ROOT/packages/typescript/codemirror-lang-bib"
pnpm build:scss
pnpm build:ts
pnpm build:scss

cd "$FLUSTER_IOS_ROOT/packages/webview_utils"
pnpm build:ts
pnpm build:tailwind


cd "$FLUSTER_IOS_ROOT"

WIREIT_PARALLEL=5 pnpm build:webviewsMac
