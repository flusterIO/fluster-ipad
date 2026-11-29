set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$FLUSTER_IOS_ROOT}"

cd "$FLUSTER_IOS_ROOT"
turbo docgen --force

cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
FLUSTER_PROD_BUILD=true pnpm build:tsProd
pnpm build:scss
pnpm copy:katexcss
pnpm copy:scss_input

cd "$CONUNDRUM_MONOREPO_ROOT/packages/swift/conundrum_swift"
pnpm build:macSwiftProd

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm build:macProd
cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/wasm/conundrum_wasm"
pnpm buildProd

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm copy:globalCSS


cd "$FLUSTER_IOS_ROOT/packages/typescript/codemirror-lang-bib"
pnpm build:scss

FLUSTER_PROD_BUILD=true pnpm build:ts
pnpm build:scss

cd "$FLUSTER_IOS_ROOT/packages/webview_utils"
pnpm build:tsProd
pnpm build:tailwind


cd "$FLUSTER_IOS_ROOT"

WIREIT_PARALLEL=5 pnpm build:webviewsMacProd
