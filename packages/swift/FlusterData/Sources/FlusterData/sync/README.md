# Sync

Fluster syncs notes between a person's devices (Mac, iPad) through their own iCloud
account. There is no Fluster server.

## The shape of it

```
 local store (SwiftData)          envelope store (SwiftData + CloudKit)
 NoteModel, PaperModel, …   <-->  CKModelRecord rows   <-- CloudKit -->  other devices
            ^                         ^
            '------ SyncEngine -------'
                       ^
                   CloudSync  (decides when to run)
```

* **The local store** is the app's normal store. It has relationships and `.unique`
  attributes, which CloudKit can't hold, so it never touches CloudKit
  (`cloudKitDatabase: .none`).
* **The envelope store** (`CKModels.swift`) holds one CloudKit-safe record type,
  `CKModelRecord`: a record id (`Note:<id>`), a type name, the model's data as JSON, a
  timestamp, and a deletion date. Apple's SwiftData/CloudKit mirroring moves these rows
  between devices. Every synced type shares this one record type, so adding a synced
  type never changes the CloudKit schema.
* **`SyncEngine`** copies changes between the two, one pass at a time: first *import*
  (apply what other devices wrote), then *export* (write what this device changed). It
  never talks to the network.
* **`CloudSync`** runs a pass when the app becomes active, a couple of seconds after
  local edits are saved, and shortly after CloudKit delivers remote changes.

## Files

| File | What it is |
| --- | --- |
| `../CKModels.swift` | The envelope record and helpers for reading and writing it. |
| `sync_record_type.swift` | `SyncRecordType`, the protocol each synced type implements. |
| `record_types/*.swift` | One conformance per synced type: notes, paper pages, bibliography entries, PDFs, PDF page markup, images. |
| `sync_engine.swift` | The import/export logic, including conflicts and safety checks. |
| `sync_state.swift` | `SyncState`: what this device last agreed with the cloud, saved as JSON. |
| `sync_coding.swift` | JSON encoding, hashing and the millisecond time grid. |
| `cloud_sync.swift` | When to sync, and wiring to the app's containers. |
| `seed_ids.swift` | Fixed ids for the notes every install creates, so they don't duplicate. |

Tests live in `Tests/FlusterDataTests/sync/`. They simulate two devices, each with its
own stores and clock, and a fake CloudKit that can delay or drop deliveries.

## How a pass decides what to do

For each record, the engine compares three versions: the cloud's, the local one, and
the one it last agreed on (`SyncState.Entry`: the cloud record's timestamp and the local
model's fingerprint at that moment).

**Import**, for each cloud record whose timestamp changed since last time:

| Cloud | Local | Result |
| --- | --- | --- |
| Deleted | Missing | Nothing to do. |
| Deleted | Unchanged since last sync | Deleted here (subject to the mass-deletion check). |
| Deleted | Changed here | Kept: an edit beats a deletion. It's written back to the cloud. |
| Unreadable | Anything | Skipped and counted as `failed`; retried only when the record changes. |
| Changed | Missing | Inserted (an edit beats a local deletion, too). |
| Changed | Unchanged | Applied. |
| Changed | Changed here | **Conflict**: the version *edited* last wins (by each payload's `utime`, not by when it synced). For notes, the losing text is kept as a new note tagged `sync-conflict`. |

"Changed here" also covers one subtle case. Two devices can upload at nearly the same
time, before either has received the other's change. CloudKit then keeps only one, so
the other device's upload is replaced by a record that never saw it. Each write
therefore records which version from another device it builds on
(`CKModelRecord.basedOn`). A device whose own last write is replaced by a record that
doesn't build on it treats that as a conflict.

**Export**: every local model whose fingerprint differs from the agreed one is written
to the cloud. A model that had synced and is now gone is written as a tombstone.

## Safety

* **Mass deletion.** If one pass would delete more than
  `max(25, half of that type's synced records)`, in either direction, it refuses. It
  does nothing and logs an error. This guards against an emptied store or a bug wiping
  every device.
* **Replaced store.** `SyncState` records which local store it describes (file name and
  creation date). If the store is replaced, the state is discarded and everything is
  compared afresh, so nothing counts as deleted; the cloud's notes simply come back.
* **Tombstones are kept** in the cloud, so a device that was offline for months still
  learns about deletions.
* **Order doesn't matter.** CloudKit delivers records in any order. A paper page that
  arrives before its note waits (`deferred`). A citation whose bibliography entry hasn't
  arrived is applied and linked later (`pendingLinks`).

## Adding a synced type

1. Write a `Payload` struct conforming to `SyncPayload`. Include only what can't be
   rebuilt on the device, and sort any collection whose order doesn't matter, so the
   same data always encodes to the same bytes.
2. Write a `SyncRecordType` conformance in `record_types/`. Look at `pdf_sync.swift`
   for a simple one and `note_sync.swift` for one with relationships.
3. Add it to the import and export lists in `SyncEngine.sync()`, after anything it
   refers to.
4. Add payload round-trip tests and a two-device test.

Once shipped, never change a `typeName`. Only add payload fields as optionals, because
older app versions must still be able to read newer records. A record an older version
can't decode is skipped, not destroyed.

## What isn't synced

* Anything derived: parsed HTML, table of contents, search text and equations. Each
  device re-parses the note. (Summaries do sync.)
* `lastRead`, file-system paths, and per-device settings.
* Subjects, topics and tags aren't records of their own: they travel as names inside
  each note and are matched by name on arrival (case-insensitively).

## Known limitations

* **Paper pages** use whole-page last-writer-wins. Two devices drawing on the same page
  offline keep only the later drawing; there's no conflict copy for drawings.
* **PDF markup** works the same way, per PDF page: each page's record id is derived from
  the PDF and page (`PdfMarkupModel.id(pdfId:pageIndex:)`), so two devices marking up the
  same page offline write the same record, and the later edit wins.
* **Metadata conflicts** (bookmark, subject, tags) are also whole-record: the note
  edited last wins all of its fields. A conflict copy is made only when the text differs.
* **Mac file-system sync.** On the Mac, notes can mirror a folder on disk. Sync treats
  those notes like any other. If an external editor and another device change the same
  note at the same time, the usual conflict rule applies.
* **Existing Mac installs** created their seed notes with random ids before `SeedIDs`.
  Those notes may appear once more on the first sync.
* **Clocks.** Conflicts are decided by device clocks. A device with a badly wrong clock
  can win (or lose) conflicts it shouldn't. Nothing is deleted either way, since the
  losing note text is kept.
* **Changing the state format.** If a change to `SyncState` can't read old files, bump
  `SyncState.currentVersion`. Every device then starts over safely, re-comparing
  everything without deleting anything.
