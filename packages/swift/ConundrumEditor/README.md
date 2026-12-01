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
| `showLineNumbers` | Line-number gutter (default `true`). |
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

## Vim mode: plan (not implemented)

Vim mode will come from **Neovim**, not from a hand-written keymap. Helix was considered too.

Why Neovim over Helix:

1. **It has an embedding API.** `nvim --embed` speaks msgpack-RPC. `nvim_buf_attach` streams every buffer
   change, which is exactly the "keep `text` in sync" contract, and `nvim_input` takes keys. Helix has no
   embedding or RPC interface. Getting its text out would mean scraping its screen or saving to disk.
2. **It's actual vim.** Helix is modal but selection-first (Kakoune-style), so vim muscle memory doesn't carry over.
3. **It's proven in Swift on macOS.** VimR's `NvimView` SwiftPM module bundles the `nvim` binary and runtime files.
4. Neovim isn't a Lua library. It's a C program with an embedded Lua runtime. We'd run it with `--clean` so
   no user config or plugins are needed.

How it plugs in (behind a `vimMode: Bool` on the view):

* A `NeovimBackend` replaces `EditorEngine` for that view. Ghostty's input still goes through
  `TerminalInputDecoder`, and the resulting events are translated to Neovim key notation (`<C-x>`,
  `<Esc>`, `<Up>`) for `nvim_input`.
* `nvim_buf_attach` `on_lines` events update the text, and the binding is published exactly as today.
* For drawing, either:
  * (a) attach as a UI (`nvim_ui_attach` with `ext_linegrid`) and convert `grid_line` events into VT
    output for the same in-memory session, or
  * (b) on macOS, run Neovim's own TUI on a PTY and pipe the PTY bytes into the session, with a second RPC
    connection (`--listen`) just for `nvim_buf_attach`. Option (b) is less code, but (a) is the only one
    that also works on iPad.
* Highlighting in vim mode comes from Neovim (its bundled `bib` syntax, or a tree-sitter parser).

Platform reality:

* **macOS:** bundle `nvim` and its runtime in the app as a signed helper and launch it as a child process.
  The sandbox allows this for executables inside the app bundle.
* **iPadOS:** apps can't launch child processes, so Neovim would have to run in-process, linked as
  `libnvim`. That's a porting job: the libuv loop runs on its own thread, there's one instance per
  process because of global state, and `exit()` paths have to be trapped. Helix would hit the same wall,
  plus it loads tree-sitter grammars as dynamic libraries. Ship macOS first and keep vim mode off on iPad
  until the in-process build is proven.
