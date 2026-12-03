# Bug Log

- PRIORITY: The editor needs to sync the editor content with the file system, if the editor content changes and that note is linked to the file system. I don't even know if this is already in place since I'm too broke to subscribe to my own app.
- The snippets sometimes don't expand for components, like in this syntax specifically, it won't expand between a code block and the youtube component, but it exapnds fine after the youtube component. If this becomes to cumbersome with tree-sitter alone, let me know and we can begin work on the LSP, but that's a big task and I'm broke, so I may only be able to afford access to you for a month.

````
```python -- title="my_title.py"
def gamma(beta):
    return 1 / np.sqrt(1 - beta**2)
```

It fails to expand here

<Youtube
url="..."
sidebar
right
/>

but expands find here.
````

- We need better math snippets. For one, `xyz**` should expand into `xyz^{<cursor here>}`, similar to the `**` exponent operator in most programming languages.

## 2026-12-03: `MarkdownNote.plainText` holds HTML (at least for the seeded "Welcome To Fluster!" note)

- Seen through the chat: the assistant read `plainText` and got `<div class="cdrm-body-container …">…`.
- Assistant + Spotlight index no longer use `plainText` (assistant uses `conundrumToAIInput`, the
  index uses the source). Spotlight state moved to `spotlight_index_state_v2.json` to re-index.
- **Root cause (found 2026-12-03):** `run_conundrum` (conundrum repo,
  `packages/rust/conundrum/src/lang/runtime/run_conundrum.rs`) hard-codes
  `compile_target: ConundrumCompileTarget::Html` and ignores `opts.target`; `ConundrumDocument`'s
  `compile_multithreaded` always calls `to_html_js_component`, and `render_app_embedded` always
  wraps the result in the HTML template. So `.plainText`, `.markdown` and `forAiInput` all return
  HTML. The assistant now reads the note's source instead of `conundrumToAIInput`.
- **Fixed 2026-12-03 (not yet compiled):** `run_conundrum` uses `opts.target`; text targets skip the
  HTML template (see the conundrum repo's `docs/ai_notes/todo.md`, "Text compile targets"). Swift:
  the summary button now asks for `.html`, the assistant reads `conundrumToAIInput` again (source as
  fallback), and `PlainTextRefresh` (Fluster Desktop, `features/search/domain/`) re-renders every
  note's `plainText` once on launch.
- Original plan: set `compile_target` from `opts.target`, compile with the
  target's trait (`to_markdown` / `to_plain_text` / `to_mdx_component`), and skip the HTML template
  for non-HTML targets. Check callers that pass `.markdown` but may rely on HTML (the streamed note
  summary in `generate_editing_note_summary_button.swift`, `conundrum_text_utils.swift`), and
  `todo!()`s reachable from the text targets (e.g. `ConundrumFunction::to_conundrum_component`).
  Global search (`global_search_page.swift`, `note_search_result_item_view.swift`) still matches
  and highlights against `plainText`, so it's affected too.
