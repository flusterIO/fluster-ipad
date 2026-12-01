#!/usr/bin/env bash
# Saves the changes made to packages/rust/vendor/helix (relative to its checked-out tag) into
# conundrum_helix's patch file, which is what scripts/helix/setup_helix.sh applies on a fresh checkout.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
helix="$root/packages/rust/vendor/helix"
tag="$(git -C "$helix" describe --tags --exact-match HEAD)"
patch="$root/packages/rust/conundrum_helix/patches/helix-$tag-embedded.patch"

# Include new files: stage everything temporarily, diff the index, then unstage.
git -C "$helix" add -A
git -C "$helix" diff --cached --binary > "$patch"
git -C "$helix" reset -q

echo "Saved $(grep -c '^diff --git' "$patch") changed files to $patch"
