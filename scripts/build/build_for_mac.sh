set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$FLUSTER_IOS_ROOT}"

echo $CONUNDRUM_MONOREPO_ROOT

cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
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
