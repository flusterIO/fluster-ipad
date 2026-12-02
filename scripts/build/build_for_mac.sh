set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# Conundrum lives in its own repository, by default next to this one.
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$(cd "$FLUSTER_IOS_ROOT/../../rust/projects/conundrum" 2>/dev/null && pwd)}"
if [ -z "$CONUNDRUM_MONOREPO_ROOT" ] || [ ! -d "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum" ]; then
  echo "Couldn't find the Conundrum repository. Set CONUNDRUM_MONOREPO_ROOT to its path." >&2
  exit 1
fi

echo $CONUNDRUM_MONOREPO_ROOT


# 1. Generate types first so every later step sees the latest Rust types.
cd "$CONUNDRUM_MONOREPO_ROOT"
just clean_both_repos
turbo docgen --force
cargo clean


cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
just clean_both_repos
pnpm build:ts
pnpm build:scss
pnpm copy:katexcss
pnpm copy:scss_input

cd "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift"
pnpm build:macSwift
pnpm copy:extraSwift

# Helix (ConundrumEditor vim mode): vendored Helix + patch, bib snippets, Rust -> Swift (release).
bash "$FLUSTER_IOS_ROOT/scripts/helix/setup_helix.sh"
node "$FLUSTER_IOS_ROOT/packages/rust/conundrum_helix/scripts/generate_bibtex_snippets.mjs"
"$FLUSTER_IOS_ROOT/packages/rust/conundrum_helix/build.sh" package

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm build:mac

cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/wasm/conundrum_wasm"
pnpm build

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
