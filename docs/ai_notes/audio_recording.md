# Audio recording, the Audio component and the Assets page

Record a lecture or meeting into the note you're writing, mark moments as you go, embed the
recording with Conundrum's `Audio` component, and play any moment back from an `audio:` link.
Recordings are transcribed on device. The Assets page lists recordings and images with the ids
notes embed them by.

## Ids

- `AudioRecordingModel.name` is the id notes use (`<Audio id="lecture-4" />`,
  `audio:lecture-4@12:30`). Unique when set; `reference` is `name ?? id`, so recordings from
  before names still resolve by their database id. `AudioRecordingModel.lookup` finds by name,
  then id.
- `ImageModel.name` is the image's id (`<Image src="my-diagram" />`); images synced from the notes
  folder can also be embedded by `fsPath`. `ImageModel.lookup` finds by name, then path.
- `AssetName` (FlusterData) validates ids (letters, digits, `-`, `_`: what Conundrum accepts in
  `audio:` links) and sanitizes titles and file names into ids.

## Conundrum side

- `Audio` component (`conundrum/src/lang/lib/ui/components/media/audio/`): `id` (required),
  `title`, sizable props. HTML is a card linking to `audio:<id>`
  (`templates/components/media/audio/audio.html`); Markdown is `[🎙 title](audio:id)`. Docs in
  `embedded/component_docs/audio-*.mdx` (`Audio??`); config in
  `ecosystem/docgen/component_configs/configs/audio.rs`.
- `audio:` links (`parsers/markdown/links/audio_timestamp.rs`): `audio:<id>` or
  `audio:<id>@m:ss` / `@h:mm:ss` → `MarkdownLinkTarget::AudioTimestamp(AudioTimestampLink)`, written
  back out as the same `href`.
- `UIParams.asset_base_url` (uniffi default `nil`): when set, an `Image` whose `src` has no scheme or
  leading `/` loads from `<base>image/<src>`. Fluster passes `FlusterAssetURL.base`
  (`fluster-asset://`) everywhere it builds `UiParams`.
- `AudioIntegration??` (`conundrum_docgen/templates/docs/embedded/in_content/audio.cdrm`) is the
  user guide.

## Fluster side

- **Serving assets:** `FlusterAssetSchemeHandler` (FlusterSwift `features/assets/`) serves
  `fluster-asset://image/<ref>` and `fluster-asset://audio/<ref>` from the library, using
  `FlusterIntentRouter.shared.modelContainer`. Registered on both apps' webview configurations.
- **Links:** the webview containers send link clicks to `PdfViewerState.open(url:)` and
  `AudioPlayer.open(url:)`, which takes `audio:` URLs (`AudioLink`) and plays by reference.
- **Recording:** `AudioRecorder` names a recording when it starts (`recording-yyyy-MM-dd-HHmm`,
  made unique), so Mark Moment (⌥⌘K) can insert `⏱ [12:34](audio:<name>@12:34)`. Stop inserts
  `recording.component` (`<Audio id="…" title="…" />`) through `NoteInsertionCenter`, then
  transcribes.
- **Transcription:** `AudioTranscription` (SpeechAnalyzer + SpeechTranscriber with
  `.audioTimeRange`), segments stored as JSON on the recording.
- **Playback:** `AudioPlayer` + `.audioBar()` (player bar, transcript popover, Audio menu on the
  Mac via `AudioCommands`).
- **Assets page:** `AssetsPage` (FlusterSwift `features/assets/assets_page.swift`). Segmented
  Recordings / Images / 3D Models (placeholder). Lists with a detail pane (or the detail alone in
  compact widths): edit title and id (validated, unique), play, transcript, copy or insert the
  component or link, delete. Import imports audio files (transcribed) or images
  (`ImageModel.save`, converted when needed). Mac: `MainViewKey.assets` in the sidebar's search
  section. iPad: the Assets tab in the sidebar's Fluster section.

## Sync

`AudioRecordingSync` carries `name` (optional in the payload, so older payloads decode).

## Not done yet

- Renaming an id doesn't update notes that use the old one.
- 3D models: the page has a placeholder; there's no model storage or component yet.
- Transcripts aren't in Spotlight or the assistant's tools yet (`transcriptText` is ready).
- `video:` timestamp links are still unparsed (`video_timestamp.rs` is a stub).
