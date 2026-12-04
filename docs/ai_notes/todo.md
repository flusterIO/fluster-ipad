# Fluster to-do list (AI notes)

Kept by Claude. Checked at the start of work and whenever a new goal might be in reach.
Newest decisions go at the top of each section. Mark items `[x]` when done, with the date.

## Next version: priority

See `roadmap_apple_features.md` for the image text extraction, 3D models, sharing/teacher
view and Mac tabs brainstorm (2026-12-03).

**Priority Uno:** Integrate server scale AI. Even Siri's shit service would work if saving API keys would require running our own server, but this is incredibly important for features like note generation, summarization, research assistance and general study help. Users should be able to chat with an agent at any time, with the agent being aware of their currently focused note, their other notes, and other context from the application. It should be ran like a small, internal MCP server injecting the necessary tools into the model where needed. We might need to create an on-board vector store for this with either SQLiteVecKit or VecturaKit to save messages, tool definitions and other vectorized data... even a pointer back to the note in SwiftData, after that note has been vectorized.

- Also, we're going to need to support audio transcription as some point. The user should be able to embed an audio player directly in their note that plays a recording, with the ability to link to specific timestamps using the existing link syntax.

#### Mac tabs (2026-12-03), compiles, not yet tried in the app

In-app tab strip (roadmap §4, first option). `AppState.mainView` / `editingNoteId` are the active
tab's values, so existing navigation code navigates the active tab unchanged; the sidebar's Note
section and the assistant follow the active tab for free.

- [x] `AppTab` + tab actions in `core/environment/global_state.swift`; tabs and the active tab
      restored on launch (UserDefaults `openTabs` / `activeTabId`); 20 closed tabs kept for reopen.
- [x] Strip: `features/navigation/presentation/main_tab_strip/` (shown with 2+ tabs, like Safari;
      drag to reorder, close on hover, context menu). Note tabs are named after the note.
- [x] Commands (`tab_commands.swift`): ⌘T, ⌘W (closes the window on the last tab), ⇧⌘T,
      ⇧⌘[ / ⇧⌘], ⌘1–9 (⌘9 = last).
- [x] ⌘-click opens a note in a background tab, and "Open in New Tab" context menu: dashboard
      lists, continue card, search results, chat source chips (assistant panel chips: ⌘-click
      only; the inspector is outside the `AppState` environment object).
- [ ] Try it: check ⌘W / ⌘1–9 aren't swallowed by the Ghostty editor's own keybindings, and that
      the system "Close" item doesn't also fire on ⌘W.
- [ ] Later: pinned tabs, middle-click to close, an "Always show tab bar" setting,
      `listOpenTabs` assistant tool, native window tabs / per-window state.

#### Assistant (2.0), built 2026-12-03, compiles (Xcode 27.1, 2026-12-03)

Decisions: deployment target stays macOS 26; every AI feature is gated `@available(macOS 27, *)`
and the app is built with the macOS 27 SDK (Xcode 27). Mac first, iPad later. No vector store yet:
Apple's `SpotlightSearchTool` over our own Core Spotlight index does retrieval.

- [x] **Spotlight index** (all OS versions): `FlusterAI/assistant/note_spotlight_indexer.swift`,
      applied in `ContentView` via `.indexesNotesInSpotlight` (launch + 3 s after saves; opening a
      Spotlight result opens the note).
- [x] **Assistant core** (`FlusterAI/assistant/`): `FlusterAssistant` (PCC first, on-device
      fallback on quota/network/service errors, context-overflow rebuild with a recap, streaming,
      quota state, conversation saved to Application Support), tools: Spotlight search,
      currentNote, readNote, listNotes, openNote, createNote, noteCitations.
- [x] **Mac inspector**: `features/assistant/` (toolbar ✨ button, Tools ▸ Assistant ⌥⌘A, source
      chips that open notes, quota label with the system's limit options). `AppState.showAssistant`.
- [ ] **You:** request the Private Cloud Compute managed entitlement (needs the App Store Small
      Business Program), add it to the app's entitlements, test on macOS 27. Applied; website
      errors, emailed Apple, waiting (2026-12-03). Once granted, only the entitlements file
      changes: `AIPreferences.hasPrivateCloudComputeEntitlement` reads the signed entitlement.
- [x] PCC without the entitlement no longer crashes (2026-12-03): FoundationModels `fatalError`s
      on the first PCC request (uncatchable, and `availability` still says `.available`), so
      `AIPreferences.allowsServerModel` now requires the entitlement (SecTask, macOS only; iOS
      returns false) and `refreshStatus()` skips quota reads without it.
- [x] Fixed: assistant crashed on first message (2026-12-03). `AssistantToolContext.host` was
      `unowned` and nothing else owned the `AppAssistantHost`; now held strongly (no cycle).
- [x] Fixed: `ConundrumMCPClient.endpoint` is `nonisolated` so the app can compare it across
      modules (2026-12-03).
- [x] First compile (2026-12-03).
- [ ] Check the model actually calls `SpotlightSearchTool` (a forum thread reports it sometimes
      isn't invoked); if not, add our own `searchNotes` tool.
- [ ] Move summarize / study guide / research suggestions onto the assistant.
- [ ] iPad chat.

#### Chat page + Conundrum server (2026-12-03), compiles (2026-12-03)

- [x] **Server port setting + launcher**: Settings › Conundrum Server (port, status, Start/Stop/
      Restart, choose the `cdrm` CLI as a security-scoped bookmark; always runs `cdrm run-server`
      (2026-12-03: CLI only, no bare `cdrm_server` binary, so installing the CLI is enough), "Start with Fluster", log).
      `core/networking/conundrum_server/conundrum_server_controller.swift`. Sandbox now allows
      incoming connections (`ENABLE_INCOMING_NETWORK_CONNECTIONS = YES`) so the child server can
      listen. A server started from the app inherits the sandbox: data lives in Fluster's
      container, not ~/Library/Application Support/conundrum.
- [x] 2026-12-03 **Decided: bundle the `cdrm` CLI in the Mac app.** A sandboxed app can't run
      programs outside its bundle/container, so picking ~/.cargo/bin/cdrm never worked (removed).
      `scripts/build/bundle_cdrm.sh` (run by build_for_mac\*.sh) builds `cdrm` (arm64, release) into
      apps/fluster_desktop/Helpers/cdrm (gitignored) and ad-hoc signs it with
      apps/fluster_desktop/cdrm.entitlements (app-sandbox + inherit). Xcode's "Embed Conundrum CLI"
      Copy Files phase puts it in Contents/MacOS with Code Sign On Copy (keeps the entitlements).
      Untested: first build + App Store validation of the embedded tool.
- [x] **Per-feature AI settings** (`FlusterAI/ai_preferences/`): Chat and Assistant panel pick
      Server scale / On device; Dashboard insight and Note summaries pick Enabled / On device only
      / Off (default: on device, as before). Wired into the dashboard card, both summary paths,
      the assistant panel and chat. Settings › AI features.
- [x] Fixed: `generateNoteSummary` returned the note's own text instead of the model's summary.
- [x] **Chat page** (`features/chat/`, macOS 27): saved conversations (pinned / date groups,
      search, rename, delete), streaming replies with Markdown, sources, steps, copy/retry, note
      attachments, open-note toggle, model menu, Conundrum server popover (start it, see tools).
      Conversations: `ChatLibrary` + `LocalChatConversationStore` (JSON in Application Support),
      behind `ChatConversationStore` so a server-backed store can replace it.
- [x] **MCP client** (`FlusterAI/assistant/mcp/`): Streamable HTTP (`/api/mcp`, JSON or SSE),
      initialize / tools/list / tools/call; each server tool becomes a Foundation Models tool with
      a schema built at runtime from its JSON Schema (`MCPToolBridge`).
- [ ] Conundrum server: real MCP tools (vector search over notes, chat memories) — only `hello`
      exists today. Then a server-backed `ChatConversationStore`.
- [ ] Render display math in chat (LaTeX shows as source for now).

#### File system write-back (2026-12-03), not yet compiled

- [x] Settings › Synchronization › "Write edits back to files" (off by default, Pro, needs the
      notes-directory bookmark). `fs_sync/domain/fs_note_write_back.swift`: 1.5 s after saves stop
      (and after each sync), writes notes whose text differs from their file. Never overwrites a
      file changed outside Fluster (compares with the last known disk hash, or the last sync time
      the first time); skips and requests a sync instead, and lists skipped files in Settings.
      Doesn't recreate deleted files or create files for notes that have none.
- [ ] Maybe: create files for new notes (needs a folder/naming rule).

### 1. Custom Helix command-mode commands → app events

Let the Ghostty/Helix editor run app actions from `:` commands, via a list of enum values passed
to `ConundrumEditor`. Uses: save the note, submit the bib editor modal, later formatting via LSP.

Design (agreed 2026-12-02):

- [ ] **Vendored Helix** (`packages/rust/vendor/helix`, `embedded` feature): a runtime
      host-command registry (name, aliases, doc), checked _before_ `TYPABLE_COMMAND_MAP` in
      `helix-term/src/commands/typed.rs` (`execute_command_line`, `command_line_doc`,
      `complete_command_line`) and `helix-term/src/commands.rs`
      (`MappableCommand::execute`, `FromStr`), so commands work typed, completed, documented
      and from `[keys]` bindings. Checking first lets the app override built-ins (`:w`, `:wq`, `:q`).
- [ ] **conundrum_helix**: command list in `HelixSessionOptions`; new delegate callback
      `run_command(name, args)` on `HelixSessionDelegate`.
- [ ] **ConundrumEditor**: protocol for a command enum (name, aliases, help) +
      `ConundrumEditor(commands:onCommand:)`.
- [ ] **Mac note editor** (`mdx_editor_webview.swift`): `:w` → save / re-render preview. Route the
      existing Cmd+S button (`renderHelixPreview`) through the same event.
- [ ] **Bib editor modal**: `:wq` (or similar) → submit.
- [ ] **Formatting**: once the LSP works, Helix's built-in `:format` may be enough; only add a host
      command if formatting should use our own Conundrum formatter.
- Open question: overridden built-ins _replace_ Helix's behaviour (right for `:w`, which only writes
  the temp file) or run _before_ it? Decide per command.
- Needs one Rust rebuild (`packages/rust/conundrum_helix/build.sh`). Bundle the Rust item below
  into the same rebuild.

### 2. Helix snippets

- [x] 2026-12-02 **Math snippets** rebuilt to match the webview editor's triggers: generated by
      `packages/rust/conundrum_helix/scripts/generate_math_snippets.py` into
      `snippets/conundrum_math.json` (106 snippets); no backslash needed inside math. Old math
      entries removed from `snippets/conundrum.json`; `languages.rs` loads both files.
      **Needs a Rust rebuild + `cargo test` to take effect** (snippets are compiled in).
- [ ] Component snippets: add Color, Hr, YouTube; check props against
      `packages/webview_utils/.../embeddable_mdx_components/*/..._props_schema.ts` and the in-app
      docs (`docs/in_content_docs`); cover Mermaid, citations, tags, `Docs??` commands.
- [ ] Load snippets from the bundled Helix runtime folder at startup instead of `include_str!`, so
      snippet edits stop needing a Rust rebuild.
- Not ported: the webview's `x**` → `x^{…}` superscript snippet. Helix only auto-triggers
  completion on word characters, so it couldn't fire on `**`.

## Version 2

- [ ] Integrate the full Conundrum server, with all its database models, as a robust memory layer.
      Conundrum-side groundwork (generic data table, `DataTableFieldType`) is tracked in
      `~/Desktop/rust/projects/conundrum/docs/ai_notes/todo.md`.
- [ ] A complete Conundrum LSP for the Helix editor (snippets are the stopgap until then).

## Follow-ups from 2026-12-02

### Release / App Store

- [x] 2026-12-02 **CloudKit schema** deployed to Production (`CD_CKModelRecord`, all fields).
      To change `CKModelRecord` later: run the Mac **Debug** build with env var
      `FLUSTER_INIT_CLOUDKIT_SCHEMA=1` (DEBUG-only code; Release builds skip it), then deploy again.
      Production is additive-only; never use Reset Environment on Production.
- [ ] Test Production sync: temporary entitlement
      `com.apple.developer.icloud-container-environment = Production` in a Debug build, removed
      before archiving.
- [ ] **iPad next build** must include the `HELIX_RUNTIME` crash fix
      (`ConundrumEditor.prepareProcessEnvironment()`); the 1.0 build in review predates it.
      Only triggers with vim mode on (off by default).
- [ ] Mac: add the **Push Notifications** capability (Signing & Capabilities) so the provisioning
      profile matches the new `aps-environment` entitlement. Without it Core Data logs "Giving up
      waiting to register for remote notifications" and the Mac only syncs on launch/foreground.
- [ ] Mac: bump `CURRENT_PROJECT_VERSION` on every upload (Mac build numbers must always increase).
- [ ] Optional: `ITSAppUsesNonExemptEncryption = NO` in both Info.plists (skips the export
      compliance question on each upload).
- [ ] Optional: a "Get Pro" row in iPad Settings opening `ProPaywallView` (paywall is currently
      only reachable at the 10-note limit; reviewers sometimes flag that).

### Ghostty / Helix editor

- [ ] With the next Rust rebuild: in `conundrum_helix/src/session.rs` `prepare_process`, skip
      `std::env::set_var("HELIX_RUNTIME", …)` when the value is already set (belt and braces for
      the Swift fix).
- [ ] Report upstream to `libghostty-spm`: Ghostty keeps a pointer to the process environment
      after `ghostty_init`; any later `setenv` that adds a variable can free it, and the next
      `ghostty_config_finalize` reads freed memory.
- [ ] Verify Cmd+S reaches the hidden "Render Preview" button while the Ghostty view has focus;
      if Ghostty swallows it, handle it at the terminal level.
- [ ] Verify each mapped Helix theme (`features/editor_theming/code_editor_theme_helix.swift`);
      swap any that look wrong. Material Light, Xcode Light/Dark and Aura use nearest matches.
- [ ] Conundrum parse errors aren't shown in Helix mode (`setEditorError` returns early); find a
      place to surface them.

### Unverified (written 2026-12-02, not yet compiled by Claude)

- `image_sync.swift`, `cloud_sync.swift` fixes, Mac push entitlement, `ck_schema_initializer.swift`,
  on-save handling, `base16_terminal_light` theme, `helix_themes.swift` + theme mapping.
  The `HELIX_RUNTIME` fix was confirmed working by Andrew on 2026-12-02.
