# Audio recording and transcripts

Record a lecture or meeting into the note you're writing, mark moments as you go, and play any
moment back from a link in the note. Recordings are transcribed on device.

## Recording

- **Start:** the mic button in the editor toolbar (Mac) or the floating buttons (iPad), or
  Audio › Record Audio (⌥⌘R) on the Mac. All call `AudioRecorder.shared.toggle()`.
- **While recording:** `.audioBar()` (at the window root) floats a glass bar at the bottom: time,
  level meter, Mark Moment (⌥⌘K), Pause, Stop and Save, Discard. It doesn't block the editor.
- **Mark Moment** inserts `⏱ [mm:ss](fluster-audio://play?id=…&t=…)` through
  `NoteInsertionCenter`, at the cursor in the webview editor or the end of the note with Helix.
  ⌥⌘M was avoided because it's Minimize All on the Mac.
- **Stop** saves an `AudioRecordingModel` (AAC, mono, 64 kbps: about 30 MB an hour), inserts
  `🎙 [Recording, <date>](fluster-audio://play?id=…) (duration)` and starts transcription.
- The recording remembers the note it was made in (`noteId`, from
  `NoteInsertionCenter.activeNoteId`).
- Permissions: `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in both
  apps' Info.plist; `ENABLE_RESOURCE_ACCESS_AUDIO_INPUT` for the Mac sandbox.

## Transcription

- `AudioTranscription` uses `SpeechTranscriber` + `SpeechAnalyzer` (macOS/iPadOS 26) with
  `.audioTimeRange`, so each result keeps its time. The first run in a language may download
  Apple's model (`AssetInventory`).
- Segments are stored on the recording as JSON (`transcriptData`) with plain `transcriptText`
  for search. `inProgress` and `failures` drive the transcript popover's states; a failed or
  missing transcript has a Transcribe button.

## Playback

- The webview containers send `fluster-audio://` links to `AudioPlayer.shared.open(url:)`, next
  to the PDF links. The player loads the recording (`AudioPlayer.attach` gives it the model
  context) and seeks to `t`.
- The player bar: ±15 s, play/pause (⌥⌘P), the current transcript line, speed (0.75–2×), Link to
  This Moment, the transcript popover, close. On the Mac these are also in the Audio menu
  (`AudioCommands`); bar shortcuts are iPad-only so they don't double up with the menu.
- The transcript popover highlights and follows the current line. Tap a line to play from it; its
  context menu inserts a link to that moment or quotes it with a link.

## Sync

`AudioRecordingSync` ("AudioRecording") carries the audio, transcript and note id. Audio is in
the record payload, which uses CloudKit external storage.

## Not done yet

- Transcripts aren't in Spotlight or the assistant's tools yet (`transcriptText` is ready for it).
- No inline `<Audio>` Conundrum component; playback is link-based.
- No recordings browser; recordings are reached from their links.
