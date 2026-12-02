# ConundrumEditor

A text editor for Fluster, drawn by [Ghostty](https://ghostty.org) through
[libghostty-spm](https://github.com/Lakr233/libghostty-spm). It replaces the CodeMirror webview editor.

For now it does one thing: keep a `String` binding in sync with the complete text of the editor.

```swift
import ConundrumEditor

struct BibSourceView: View {
  @State private var source = ""

  var body: some View {
    ConundrumEditor(text: $source, language: .bib, syntaxHighlighting: true)
  }
}
```

| Parameter | Meaning |
| --- | --- |
| `text` | Updated with the complete text after every edit. Setting it from outside replaces the document. |
| `language` | `ConundrumEditorLanguage`: `.cdrm` or `.bib`. New parsable file types are added to this enum. |
| `syntaxHighlighting` | When `false`, no grammar is loaded at all. |
| `showLineNumbers` | Line-number gutter (default `true`), in the built-in editor and in Helix. |
| `theme` | Token → style map. The default uses the 16 ANSI colours, so it follows the Ghostty theme. |
| `terminalTheme`, `terminalConfiguration` | Passed to Ghostty (`TerminalTheme`, `TerminalConfiguration`: font, size, colours). |

When switching documents, give the view a new `.id(...)` for a fresh cursor and undo history.

## How it works

```
Ghostty surface (Metal rendering, fonts, keyboard/mouse/IME)
   │ input bytes                         ▲ VT output (one synchronized frame per change)
   ▼                                     │
InMemoryTerminalSession  ── no PTY, no child process: sandbox-safe, works on iPadOS
   │                                     ▲
   ▼                                     │
TerminalInputDecoder → EditorInputHandler → EditorEngine → renderFrame()
                                           │
                                           └─ HighlightCache<BibLaTeXHighlighter> (incremental, per line)
```

* **`ConundrumEditorCore`** has no UI or Ghostty dependency and is what the tests cover:
  * `TextBuffer`: line storage, insert/delete/extract.
  * `TerminalInputDecoder`: xterm keys and modifiers, kitty `CSI u` keys, SGR mouse, focus and
    bracketed paste, with sequences split across reads held back until complete.
  * `EditorInputHandler`: maps input to `EditorCommand`s. `StandardInputHandler` is the default modeless
    keymap, matching what Ghostty sends on macOS (Cmd+←/→, Option+←/→, Cmd+⌫).
  * `EditorEngine`: cursor, viewport, scrolling, undo grouping, line numbers, rendering.
  * `BibLaTeXHighlighter`: entry types, keys, known/unknown fields, braced/quoted values with nesting,
    `#` concatenation, macros, numbers, LaTeX commands, inline math, and `@string`/`@preamble`/`@comment`.
    The lexer state is carried line to line, so an edit only re-lexes from that line to the bottom of the viewport.
* **`ConundrumEditor`**: `GhosttyEditorBridge` (session ↔ engine) and the public SwiftUI view.

## Current limitations

* No selection or copy yet. Shift-drag uses Ghostty's own selection, which copies the gutter too.
* Undo/redo are Ctrl+Z / Ctrl+Y, because the host app's menu takes Cmd+Z first.
* `.cdrm` has no grammar yet. It will be built on top of an existing markdown grammar.
* `InMemoryTerminalViewport`'s fields aren't documented upstream. The bridge reads `columns`/`rows` in one
  place (`ghostty_editor_bridge.swift`); adjust it there if the names differ.

## Vim mode (Helix)

`vimMode: true` swaps the built-in editor for [Helix](https://helix-editor.com), running in-process
through `packages/rust/conundrum_helix` (Rust, exposed with uniffi as `ConundrumHelix`). The Ghostty
surface, input decoding and the `text` binding work the same way; Helix renders and edits.

* Works on macOS and iPadOS: no child process, no PTY. Grammars are compiled in.
* Helix's keymap is Kakoune-style (selection first) rather than vim's. `helixConfiguration` takes a
  Helix `config.toml`, so a more vim-like `[keys]` section can be passed later.
* BibLaTeX snippets (the same set as the CodeMirror editor) expand with Tab-navigable placeholders.
* Yank/paste use the system pasteboard. `:q` restarts the editor with the current text.
* Requires the generated package: run `packages/rust/conundrum_helix/build.sh package` (the
  `scripts/build/build_for_*.sh` scripts do this) before building the app.

See `packages/rust/conundrum_helix/README.md` for details.
