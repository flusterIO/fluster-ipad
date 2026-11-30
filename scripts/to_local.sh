#!/usr/bin/env bash
set -euo pipefail

FLUSTER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -z "${CONUNDRUM_MONOREPO_ROOT:-}" && -f "$FLUSTER_ROOT/.env.local" ]]; then
  CONUNDRUM_MONOREPO_ROOT="$(sed -nE 's/^export CONUNDRUM_MONOREPO_ROOT="([^"]+)"$/\1/p' "$FLUSTER_ROOT/.env.local" | head -n 1)"
fi

if [[ -z "${CONUNDRUM_MONOREPO_ROOT:-}" ]]; then
  CONUNDRUM_MONOREPO_ROOT="$(cd "$FLUSTER_ROOT/../../rust/projects/conundrum" 2>/dev/null && pwd)" || {
    echo "Set CONUNDRUM_MONOREPO_ROOT to your local Conundrum checkout." >&2
    exit 1
  }
fi

export CONUNDRUM_MONOREPO_ROOT
python3 "$FLUSTER_ROOT/scripts/conundrum_dependency_mode.py" local "$CONUNDRUM_MONOREPO_ROOT"
cargo update -p conundrum_lang -p conundrum_config -p conundrum_lsp --manifest-path "$FLUSTER_ROOT/Cargo.toml"
