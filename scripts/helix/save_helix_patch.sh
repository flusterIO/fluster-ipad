#!/usr/bin/env bash
# Saves the changes made to packages/rust/vendor/helix (relative to its checked-out tag) into
# conundrum_helix's patch file, which is what scripts/helix/setup_helix.sh applies on a fresh checkout.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
helix="$root/packages/rust/vendor/helix"
tag="$(git -C "$helix" describe --tags --exact-match HEAD)"
patch="$root/packages/rust/conundrum_helix/patches/helix-$tag-embedded.patch"

# Include new files: stage everything into a throwaway index (the checkout's own index is left
# alone) and diff that against the tag.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
index="$tmp/index"
GIT_INDEX_FILE="$index" git -C "$helix" read-tree HEAD
GIT_INDEX_FILE="$index" git -C "$helix" add -A
GIT_INDEX_FILE="$index" git -C "$helix" diff --cached --binary > "$patch"

echo "Saved $(grep -c '^diff --git' "$patch") changed files to $patch"
