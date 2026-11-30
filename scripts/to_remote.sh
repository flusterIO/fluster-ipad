#!/usr/bin/env bash
set -euo pipefail

FLUSTER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$FLUSTER_ROOT/scripts/conundrum_dependency_mode.py" remote
cargo update -p conundrum_lang -p conundrum_config -p conundrum_lsp --manifest-path "$FLUSTER_ROOT/Cargo.toml"
