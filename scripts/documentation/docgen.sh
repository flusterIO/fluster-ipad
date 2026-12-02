set -euo pipefail
# 1. Generate types first so every later step sees the latest Rust types.
cd "$CONUNDRUM_MONOREPO_ROOT"
turbo docgen --force
