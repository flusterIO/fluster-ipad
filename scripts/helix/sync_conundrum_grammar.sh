#!/usr/bin/env bash
# Copies the Conundrum tree-sitter grammar (conundrum repo: packages/rust/tree_sitter_conundrum)
# into the Helix integration:
#
#   - parser.c, scanner.c, tree_sitter/*.h → packages/rust/conundrum_helix/grammars/conundrum/src
#     (compiled into the library by conundrum_helix/build.rs)
#   - queries/*.scm → ConundrumEditor's helix-runtime/queries/conundrum
#
# Regenerates the parser first when grammar.js is newer than src/parser.c. If the conundrum repo
# isn't checked out, the copies already in this repo are used as they are.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
conundrum_root="${CONUNDRUM_MONOREPO_ROOT:-$root/../../rust/projects/conundrum}"
grammar="$conundrum_root/packages/rust/tree_sitter_conundrum"
dest="$root/packages/rust/conundrum_helix/grammars/conundrum"
queries="$root/packages/swift/ConundrumEditor/Sources/ConundrumEditor/Resources/helix-runtime/queries/conundrum"

if [ ! -f "$grammar/grammar.js" ]; then
  echo "Conundrum grammar not found at $grammar; using the copy in $dest"
  exit 0
fi

if [ ! -f "$grammar/src/parser.c" ] || [ "$grammar/grammar.js" -nt "$grammar/src/parser.c" ]; then
  echo "==> tree-sitter generate"
  if command -v tree-sitter >/dev/null 2>&1; then
    (cd "$grammar" && tree-sitter generate)
  else
    (cd "$grammar" && npx --yes tree-sitter-cli@0.26 generate)
  fi
fi

echo "==> Syncing the Conundrum grammar"
mkdir -p "$dest/src/tree_sitter" "$queries"
cp "$grammar/src/parser.c" "$grammar/src/scanner.c" "$dest/src/"
cp "$grammar/src/tree_sitter/"*.h "$dest/src/tree_sitter/"
cp "$grammar/queries/highlights.scm" "$grammar/queries/injections.scm" "$queries/"
[ -f "$grammar/LICENSE" ] && cp "$grammar/LICENSE" "$dest/LICENSE"
echo "    $dest"
echo "    $queries"
