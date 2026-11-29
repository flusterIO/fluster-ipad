set -euo pipefail

export FLUSTER_IOS_ROOT="${FLUSTER_IOS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export CONUNDRUM_MONOREPO_ROOT="${CONUNDRUM_MONOREPO_ROOT:-$FLUSTER_IOS_ROOT}"

cd "$CONUNDRUM_MONOREPO_ROOT/packages/rust/conundrum/"
# pnpm build:rust
pnpm build:ts
pnpm build:scss
pnpm copy:katexcss
pnpm copy:scss_input


# cd "$FLUSTER_IOS_ROOT"
# WIREIT_PARALLEL=3 pnpm build:macStep2

cd "$CONUNDRUM_MONOREPO_ROOT/packages/typescript/conundrum_ts"
pnpm copy:globalCSS

cd "$FLUSTER_IOS_ROOT/packages/webview_utils"
pnpm build:ts
pnpm build:tailwind
