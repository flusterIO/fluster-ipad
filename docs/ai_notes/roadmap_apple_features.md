# Roadmap: Apple features (brainstorm, started 2026-12-03)

Living design notes for four features Andrew asked for. Kept by Claude; update as decisions are
made. Decisions marked **Decided** came from Andrew; everything else is a proposal.

1. Text extraction from images (Mac + iPad)
2. 3D models (generate, store in SwiftData and/or Conundrum, view on both platforms)
3. Sharing notes, and a teacher view (Classroom / Schoolwork)
4. Tabs on Mac (Safari-like)

The Conundrum server and its models can be extended at any time; their final shape is left open on
purpose, because it should grow with Fluster.

---

## Decisions (2026-12-03)

- **Classroom:** the long-term goal is a tool that lets teachers push students further. Math
  teachers are the first audience: plots alongside math, like a dynamic Jupyter notebook with no
  external server, which means embedding **Rhai** in Conundrum.
  - `<Logic>…</Logic>` blocks become Rhai cells that print their last value, like a Jupyter cell
    (a property to print every output).
  - Then: a function syntax in the parser so plot components can take functions, and so a block can
    call a function defined in an earlier block (shared scope across the note, in order).
  - Andrew is open to starting plots now. Needs its own design doc (Rhai engine per note, sandbox
    limits: max operations/time, no I/O; output types; plot component props; re-run on edit).
- **3D models come from image capture**, not prompts (drop path (b) from the main plan). Import
  glTF/OBJ/etc. only if cheap (Model I/O). Models must render inside notes.
- **Assets directory:** a page listing the user's assets (models first, images later) where they
  assign ids. Notes reference them as `<Model id="someModelId" …positioning props />`. The same id
  links the asset in the Conundrum database (check its tables for id/asset fields; add them if
  missing).
- **Multi-page scans:** one note per scan by default; a setting may allow one note per page.
- **Tabs:** the assistant panel follows the focused tab. Maybe a tool that reads other open tabs
  (cheap if tabs are just note ids: `listOpenTabs` + the existing `readNote`).

## Cross-cutting

**Platform floor.** App deploys to macOS/iPadOS 26, built with the 27 SDK. Gate 27-only APIs with
`#available(macOS 27, iOS 27, *)` (same rule as the assistant).

**Where code goes.**
- `FlusterData`: SwiftData models, sync record types.
- `FlusterAI`: anything model-driven (OCR cleanup, 3D scene generation), platform-neutral.
- `FlusterSwift`: shared SwiftUI views (viewers, import sheets) used by Mac and iPad.
- App targets: navigation, menus, platform-only capture UI.
- Conundrum server: tables + REST/MCP tools; the Mac talks to it through
  `ConundrumServerClient` (REST) and `ConundrumMCPClient` (MCP).

**Dual-store pattern** (needed by 3D models now, attachments and shares later). One generic
mechanism rather than one per feature:
- Every syncable item gets a stable `id` (UUID string), `contentHash` (SHA-256 of the payload),
  `utime`, and a soft-delete `deletedAt` (tombstone), in both stores.
- A `StoreTarget` setting per item type: `.swiftData`, `.conundrum`, `.both` (**Decided:** this
  option exists for 3D models, default `.both`).
- A `DualStoreReconciler` (in FlusterData, protocol-based so it's testable with a fake server):
  on launch, after local saves (debounced, like `CloudSync`), and when the Conundrum server comes
  up, it lists `(id, contentHash, utime, deletedAt)` from both sides and pushes/pulls the
  differences. Last writer wins on `utime`; payloads only move when hashes differ.
- SwiftData already syncs to iCloud through `SyncEngine`, so "SwiftData" means "on all the user's
  devices"; "Conundrum" means "on the machine running the server" (today, the Mac).
- Big binary payloads (images, USDZ) use `@Attribute(.externalStorage)` locally and CKAsset in the
  CloudKit record types.

**Note attachments** (needed by 1 and 2): there is no general attachment model today (`PaperModel`
is drawing data only). Proposal: `NoteAttachmentModel` (id, note, kind: image/model3d/file, data
(external storage), mime/UTType, sha256, caption/alt text, ctime/utime), referenced from Conundrum
source by id, e.g. `![alt](fluster://attachment/<id>)` for images and a `<Model3D id="…"/>`
component for models. Conundrum's HTML output then resolves those URLs through the existing `app://`
scheme handler.

---

## 1. Text extraction from images

**APIs.**
- Vision `RecognizeDocumentsRequest` (macOS/iOS 26): returns a `DocumentObservation` with
  paragraphs, lists, tables (cells with row/column spans), barcodes and detected data (URLs, emails,
  phone numbers). On device. This maps almost directly onto Markdown/Conundrum.
- Vision `RecognizeTextRequest` as a fallback for photos that aren't documents (whiteboards,
  slides): lines only.
- VisionKit on iPad: `VNDocumentCameraViewController` (multi-page scan with perspective correction)
  and `DataScannerViewController` (live). On Mac: Continuity Camera ("Import from iPhone ▸ Scan
  Documents") via `NSServicesMenu`/`importsItemProviders`, plus drag and drop, paste, and Photos.

**Pipeline.**
1. Input: image(s) or PDF pages (render PDF pages to images for scanned PDFs).
2. Vision → `DocumentObservation`.
3. `DocumentToConundrum` converter (FlusterAI, pure function, unit-testable): paragraphs → text,
   lists → `-`/`1.` items, tables → Markdown tables, detected URLs → links, barcodes → a note line.
   Preserve reading order; join hyphenated line breaks.
4. Optional cleanup pass with Foundation Models (setting under AI features, e.g. "Scan cleanup":
   enabled / on device only / off): fix OCR errors, turn recognizable equations into `$…$` LaTeX,
   add headings. Must never invent content; keep the raw text available ("Show original").
5. Output: a new note, or insert at the cursor in the current note. Toggle "Keep the image with the
   text" (**Decided:** optional) → stores a `NoteAttachmentModel` and inserts an image reference
   above the text.

**UI.** Mac: File ▸ New Note from Image…, drop an image on the sidebar/dashboard, editor command
"Insert Text from Image…". iPad: same plus "Scan Document" using the document camera. A preview
sheet shows image and extracted Conundrum side by side before saving.

**Open questions.**
- Multi-page scans: one note, or one note per page?
- Handwriting quality: Vision supports it, but math handwriting will be weak; is the FM LaTeX pass
  worth it, or should we leave math alone at first?
- Should Conundrum (server) also get an OCR endpoint, e.g. for batch-importing a folder of scans?

---

## 2. 3D models

**What Apple offers (checked 2026-12-03).**
- No public text-to-3D generation API found. Reality Composer Pro 3's new assistant generates 3D
  objects from prompts, but it's a tool inside the editor, not an app API.
- **Object Capture**: `PhotogrammetrySession` (macOS; photos → USDZ) and `ObjectCaptureSession`
  (iPad with LiDAR; guided capture, can reconstruct on device or hand the images to the Mac).
- **USDKit** (new at WWDC26): a first-party Swift framework for reading, building and exporting USD,
  with RealityKit integration and mesh/texture compression.
- **RealityKit** `RealityView`/`Model3D` for viewing on Mac and iPad; Safari 27's HTML `<model>`
  element can show USDZ inside our webviews (Conundrum HTML output), including orbit "stage mode".

**So "generation" means three paths:**
- (a) **Capture**: photograph a real object (iPad guided capture; Mac from a folder of photos) →
  USDZ. Highest quality, no AI.
- (b) **Describe → procedural scene**: a Foundation Models `@Generable` scene description
  (primitives, transforms, materials, labels; or domain shapes: molecule from atoms/bonds,
  function surface z=f(x,y), polyhedra, vector fields) → USDKit builds the USDZ. This is a strong fit
  for an academic app and is fully on device / PCC. Hard limit: it builds diagrams and models from
  parts, not organic sculpts.
- (c) **Import** USDZ/OBJ/glTF (Model I/O converts to USDZ).
- Later: if Apple (or a model the Conundrum server hosts) offers true text/image-to-3D, it plugs in
  as another source behind the same `Model3DSource` protocol.

**Storage** (**Decided:** SwiftData, Conundrum, or Both; default Both; keep in sync).
- SwiftData `Model3DAsset`: id, title, summary, source (capture/generated/imported), the generating
  prompt or scene JSON (so it can be regenerated or edited), `usdz` (external storage), thumbnail
  PNG, bounding box, contentHash, utime, deletedAt, optional note links.
- Conundrum: a matching table (payload as a blob or a file in the server's data dir) + REST and MCP
  tools (`list_models`, `get_model`, `create_model_from_scene`), so chat can create and find models.
- Sync via the `DualStoreReconciler` above. iPad renders from SwiftData (iCloud), so it works without
  a server, which is why Both is the default.

**Open questions.**
- Size limits: captured models can be 20–100 MB. Compress with USDKit before storing? Cap for iCloud?
- Should generated scene JSON be the source of truth (small, editable, re-renderable) with USDZ as
  a cache?

---

## 3. Sharing and the teacher view

Four layers, cheapest first; each is useful on its own.

**A. Send a copy (no server).** `Transferable` + `ShareLink`: export a note as `.cdrm`, Markdown,
PDF, or a `.fluster` package (custom UTType: note source + attachments + bibliography entries).
Importing a `.fluster` file creates the note. Works with AirDrop, Messages, Mail, Files.

**B. Live sharing between Fluster users (CloudKit, no own server).** `CKShare` on a per-note (or
per-folder) record zone, participants via the system share sheet, read-only or read-write.
SwiftData's built-in CloudKit mirroring can't use the shared database, but our sync already runs
through our own `SyncEngine`, so shared zones are an extension of it (`CKSyncEngine` for the shared
DB). Free, private, and works without accounts beyond Apple Accounts.

**C. Apple Schoolwork / ClassKit.**
- ClassKit lets teachers assign app content in Schoolwork and see progress; file-based apps can
  report progress on the exact shared file.
- ClassKit UI (macOS/iPadOS 26.4) adds `AssignedDocumentSubmissionButton` and
  `AssignedDocumentLabel` so students submit or withdraw assigned documents and see due dates
  inside our app.
- Needs the ClassKit entitlement and only works for schools with Apple School Manager (managed
  Apple Accounts). The teacher's view is Schoolwork, not Fluster.

**D. Fluster's own teacher view + production API.** For classes outside Apple School Manager and
richer feedback than Schoolwork gives.
- Concepts: Organization (optional), Class, Membership (teacher/student, invite codes), Assignment
  (instructions, due date, optional starter note), Submission (snapshot of a note + attachments,
  versioned), Feedback (inline comments anchored to source ranges, rubric/grade), Activity.
- Teacher UI on Mac and iPad: class roster, assignment board (not started / in progress /
  submitted / returned), side-by-side reading of submissions with comments, return with feedback.
- Student UI: "Assignments" sidebar section, submit button, feedback shown in the editor's gutter.
- Auth: Sign in with Apple. Hosting: a stateless HTTP API (could reuse Conundrum server code and
  types, deployed centrally) + Postgres + object storage for snapshots; push via APNs.
- Compliance before launch: FERPA (US schools), COPPA if under-13s, GDPR; data retention and
  deletion; audit log; parental consent flows. This is the bulk of the work, not the code.

**Proposal.** Ship A now. Then B (it also gives a simple teacher workflow: each student shares a
"Submissions" zone with their teacher). Add C for schools already on Apple School Manager. Build D
only once there's demand, and design its API spec early so A–C's data shapes don't fight it.

**Open questions.** Is the target first individual students/tutors (B is enough) or schools (C/D)?
Should comments exist for all shared notes (B), not just classroom submissions?

---

## 4. Tabs on Mac

Two ways:

- **In-app tab strip (proposed first).** A tab bar at the top of the detail column, like Safari:
  each tab is a note (or a page like Search/Chat), ⌘T new tab, ⌘W close, ⇧⌘[ / ⇧⌘] and ⌘1–9 to
  switch, drag to reorder, pinned tabs, middle-click/⌘-click on any note link opens in a new tab,
  "reopen closed tab" (⇧⌘T), tabs restored on launch. State: `TabsState` (array of
  `TabItem { id, noteId?, page: MainViewKey, scroll position }`) replacing the single
  `editingNoteId`. Only the active tab keeps a live editor (Ghostty terminal / webview); others
  keep their scroll position and reload when shown, so 20 tabs don't mean 20 terminals.
- **Native window tabs.** `WindowGroup(for: NoteID.self)` with `NSWindow.tabbingMode = .preferred`
  gives real macOS tabs for free, including dragging a tab out into its own window. But every window
  needs its own navigation state, and `AppState.shared` is a singleton today, so it's a bigger
  refactor. Worth doing later for "open note in new window"; the per-window state refactor would
  also make the tab strip cleaner.

**Built (2026-12-03):** the in-app tab strip. The sidebar's Note section and the assistant panel
both follow the active tab. Instead of replacing `editingNoteId`, the active tab's values live in
`AppState.mainView` / `editingNoteId` and are written back to the tab, so no navigation code had to
change. No per-tab scroll position yet. See todo.md › Mac tabs.

---

## Suggested order

1. Tabs (no external dependencies; big daily value).
2. Text extraction → introduces `NoteAttachmentModel`, which 3D models reuse.
3. Sharing A (export/import package).
4. 3D models: storage + dual-store reconciler + viewer + import, then Object Capture, then
   procedural generation.
5. Sharing B, then C; D after deciding on audience.
