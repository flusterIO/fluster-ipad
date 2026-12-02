# conundrum_helix

Runs [Helix](https://helix-editor.com) 25.07 **inside** the Fluster apps (macOS and iPadOS) as
ConundrumEditor's vim mode (`ConundrumEditor(..., vimMode: true)`). Exposed to Swift with uniffi
as the `ConundrumHelix` package (generated into `ConundrumHelix/` by `build.sh package`).

## How it works

```
Ghostty surface ── key/mouse bytes ──▶ TerminalInputDecoder (Swift) ──▶ HelixSession.sendInput
       ▲                                                                       │
       └──────────── VT output ◀── EmbeddedBackend ◀── helix_term::Application ┘
                                                    (own thread + tokio runtime)
```

* No process, no TTY, no PTY: Helix runs in-process, which is what makes iPadOS possible.
* `EmbeddedBackend` (patched into `helix-tui`) renders with crossterm's ANSI encoding into a
  buffer that's handed to Swift on every flush; the grid size comes from Swift.
* Each session has its own tokio runtime. `helix-event/integration_test` makes Helix's global
  event registry and job queue runtime-local, so sessions can be opened and closed repeatedly.
* The document is a file in the app's caches directory (Helix edits files). Every change is reported
  to Swift (`text_did_change`) through a `DocumentDidChange` hook; host updates come in through
  `set_text` as a single undoable diff.
* `:q` ends the session; the Swift side immediately starts a new one with the current text.
* Grammars are compiled in (`build.rs`, `grammars/`), not loaded as `.so` files.
* `grammars/conundrum` and the runtime's `queries/conundrum` are copied from the conundrum repo's
  `packages/rust/tree_sitter_conundrum` by `scripts/helix/sync_conundrum_grammar.sh` (run by `build.sh`;
  regenerates `parser.c` first if `grammar.js` is newer). Without a generated `parser.c` the crate builds
  without Conundrum highlighting (`cfg(has_conundrum_grammar)`).
* Clipboard: Helix's `embedded` provider calls back into Swift (NSPasteboard / UIPasteboard).
* Language servers and formatters are disabled (sandbox, and iOS can't spawn processes).

## Snippets

`snippets/bibtex.json` is generated from the CodeMirror editor's BibLaTeX definitions
(`packages/typescript/lezer/src/bibtex/snippets/biblatex.ts`) by
`scripts/generate_bibtex_snippets.mjs`, with the same defaults (recommended + optional fields as
tabstops, entries suggested at the start of a line, fields on indented lines).

They're offered by a built-in completion source (`helix-term/src/snippets.rs`,
`handlers/completion/snippet.rs`) and expanded by Helix's own snippet engine, so tabstops, Tab /
Shift-Tab and placeholders behave exactly like LSP snippets. Upstream Helix has no user-snippet API
(only LSP-provided snippets), and an LSP isn't an option on iPadOS.

Type `@art` (or `au` inside an entry) in insert mode; `Ctrl-x` opens completion manually.

`snippets/conundrum.json` is hand-written. Besides `context` (a regex on the text before the
cursor), a snippet can list syntax-tree node kinds from the Conundrum grammar in `inside` and
`outside`: the LaTeX snippets (`\frac`, `\int`, `\aligned`, …) only appear inside `math_block`,
`inline_math` and `display_math`; the block (`math`, `mathid`, `code`, `codetitle`, `section`, typed
at the start of a line) and component (`<Card`, `<Hint`, …) snippets never appear in math or code.
Inline math only counts once its closing `$` is typed.

## Building

`scripts/build/build_for_{mac,ipad}{,_prod}.sh` build this as part of the app build, right after
ConundrumSwift. On its own:

```sh
scripts/helix/setup_helix.sh   # Apple Rust targets, cargo-swift, packages/rust/vendor/helix (+ patch)
packages/rust/conundrum_helix/build.sh package   # release XCFramework + ConundrumHelix/ Swift package
packages/rust/conundrum_helix/build.sh check     # tests + type-check for macOS and iOS
```

The vendored Helix and the generated `ConundrumHelix/` package are gitignored; `setup_helix.sh`
recreates the former from the upstream tag plus `patches/helix-25.07-embedded.patch`. After editing
the vendored Helix, run `scripts/helix/save_helix_patch.sh` so the change is kept.

## Vendored Helix

`../vendor/helix` (`packages/rust/vendor/helix`) is Helix at tag `25.07` with the patch in
`patches/helix-25.07-embedded.patch` applied (`git -C ../vendor/helix diff` shows it live):

| Crate | Change |
| --- | --- |
| helix-tui | New `EmbeddedBackend` / `EmbeddedTerminal` (`backend/embedded.rs`). |
| helix-term | `embedded` feature: `Application::new_with_backend`, no signal handlers, no panic hook, no stdin read. |
| helix-loader | `register_static_grammar`: grammars linked into the binary. |
| helix-view | `embedded` clipboard provider (`set_embedded_clipboard`). |
| helix-core, helix-term | Snippet payload on non-LSP completion items + the `snippets` completion source. |

To upgrade Helix: check out the new tag in `packages/rust/vendor/helix`, re-apply the patch
(`git -C ../vendor/helix apply ../../conundrum_helix/patches/helix-25.07-embedded.patch`, fixing any conflicts), and
update `grammars/bibtex` to the revision in Helix's `languages.toml`.

`packages/rust/vendor/tree-sitter-bibtex` is only the source of `grammars/bibtex` (revision `ccfd77d`, the one
Helix 25.07 pins). Helix is MPL-2.0; the grammar is MIT.
