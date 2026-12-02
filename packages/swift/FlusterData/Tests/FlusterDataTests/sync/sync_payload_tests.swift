//
//  sync_payload_tests.swift
//  FlusterDataTests
//
//  Each synced type must survive model → payload → model unchanged, encode the same
//  way every time, and change its fingerprint exactly when its synced data changes.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Sync payloads")
struct SyncPayloadTests {
  private let source: TestStore
  private let destination: TestStore

  init() throws {
    source = try TestStore.inMemory()
    destination = try TestStore.inMemory()
  }

  /// An apply context with an empty cloud: nothing referenced is known to be deleted.
  private func applyContext(_ store: TestStore) -> SyncApplyContext {
    SyncApplyContext(modelContext: store.context) { _ in false }
  }

  /// A note with every synced field set.
  private func richNote(in context: ModelContext) throws -> (NoteModel, BibEntryModel) {
    let entry = BibEntryModel(id: "bib-1", data: Fixtures.einsteinBibtex, notes: [])
    context.insert(entry)
    let note = NoteModel(id: "note-1", markdown: MarkdownNote(body: "# Relativity\n\nBody"))
    context.insert(note)
    note.markdown.title = "Relativity"
    note.ctime = Date(timeIntervalSince1970: 1_700_000_000.123)
    note.utime = Date(timeIntervalSince1970: 1_700_000_500.456)
    note.bookmarked = true
    note.protected = true
    note.subject = try TaggablesLookup.subject(named: "Physics", in: context)
    note.topic = try TaggablesLookup.topic(named: "Gravity", in: context)
    note.tags = try ["Time", "Light", "geodesics"].map { try TaggablesLookup.tag(named: $0, in: context) }
    note.addCitation(citation: entry, strategy: .userAdded)
    note.frontMatter.title = "Front matter title"
    note.frontMatter.userDefinedId = "relativity"
    note.frontMatter.ignoreParsers = ["tags"]
    note.frontMatter.setSummary(body: "A summary", generationMethod: .localAi)
    try context.save()
    return (note, entry)
  }

  // MARK: - Notes

  @Test func aNoteRoundTripsExactly() throws {
    let (note, _) = try richNote(in: source.context)
    let payload = NoteSync.payload(of: note)

    // The cited entry exists on the destination, as it would after the entry synced.
    destination.context.insert(BibEntryModel(id: "bib-1", data: Fixtures.einsteinBibtex, notes: []))
    #expect(try NoteSync.insert(payload, in: applyContext(destination)) == .applied)
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))

    #expect(NoteSync.payload(of: copy) == payload)
    #expect(copy.markdown.body == "# Relativity\n\nBody")
    #expect(copy.subject?.value == "Physics")
    #expect(copy.topic?.value == "Gravity")
    #expect(Set(copy.tags.map(\.value)) == ["Time", "Light", "geodesics"])
    #expect(copy.citations.map(\.id) == ["bib-1"])
    #expect(copy.bibEntryStrategyMap["einstein1905"] == .userAdded)
    #expect(copy.frontMatter.summary?.body == "A summary")
    #expect(copy.frontMatter.summary?.generationMethod == .localAi)
  }

  @Test func anAppliedNoteIsMarkedForReparsing() throws {
    let (note, _) = try richNote(in: source.context)
    _ = try NoteSync.insert(NoteSync.payload(of: note), in: applyContext(destination))
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))
    // Derived data (HTML, plain text, equations…) is rebuilt on the receiving device.
    #expect(copy.markdown.isEdited)
    #expect(copy.markdown.requiresPlainTextUpdate)
  }

  @Test func updatingReusesExistingTagsSubjectsAndTopics() throws {
    let (note, _) = try richNote(in: source.context)
    let payload = NoteSync.payload(of: note)
    _ = try NoteSync.insert(payload, in: applyContext(destination))
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))
    _ = try NoteSync.update(copy, with: payload, in: applyContext(destination))
    try destination.context.save()
    #expect(try destination.count(TagModel.self) == 3)
    #expect(try destination.count(SubjectModel.self) == 1)
    #expect(try destination.count(TopicModel.self) == 1)
  }

  @Test func tagsMatchExistingOnesIgnoringCase() throws {
    destination.context.insert(TagModel(value: "PHYSICS"))
    try destination.context.save()
    let note = NoteModel(id: "n")
    source.context.insert(note)
    note.tags = [try TaggablesLookup.tag(named: "physics", in: source.context)]
    _ = try NoteSync.insert(NoteSync.payload(of: note), in: applyContext(destination))
    try destination.context.save()
    #expect(try destination.count(TagModel.self) == 1)
  }

  @Test func removingTheSummaryRemovesIt() throws {
    let (note, _) = try richNote(in: source.context)
    _ = try NoteSync.insert(NoteSync.payload(of: note), in: applyContext(destination))
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))

    var payload = NoteSync.payload(of: note)
    payload.frontMatter.summary = nil
    _ = try NoteSync.update(copy, with: payload, in: applyContext(destination))
    try destination.context.save()
    #expect(copy.frontMatter.summary == nil)
    #expect(try destination.count(NoteSummary.self) == 0)
  }

  @Test func aCitationNotHereYetIsReportedAsMissing() throws {
    let (note, _) = try richNote(in: source.context)
    #expect(
      try NoteSync.insert(NoteSync.payload(of: note), in: applyContext(destination))
        == .appliedWithMissingLinks)
  }

  @Test func aCitationTheCloudDeletedIsntWaitedFor() throws {
    let (note, _) = try richNote(in: source.context)
    let deletedEverything = SyncApplyContext(modelContext: destination.context) { _ in true }
    #expect(try NoteSync.insert(NoteSync.payload(of: note), in: deletedEverything) == .applied)
  }

  @Test func citationsResolveByKeyWhenTheEntryHasAnotherIdHere() throws {
    let (note, _) = try richNote(in: source.context)
    destination.context.insert(BibEntryModel(id: "other-id", data: Fixtures.einsteinBibtex, notes: []))
    #expect(try NoteSync.insert(NoteSync.payload(of: note), in: applyContext(destination)) == .applied)
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))
    #expect(copy.citations.map(\.id) == ["other-id"])
  }

  @Test func resolveLinksAddsACitationOnceItArrives() throws {
    let (note, _) = try richNote(in: source.context)
    let payload = NoteSync.payload(of: note)
    _ = try NoteSync.insert(payload, in: applyContext(destination))
    let copy = try #require(try NoteSync.model(withID: "note-1", in: destination.context))
    #expect(try NoteSync.resolveLinks(of: copy, from: payload, in: applyContext(destination)) == false)

    destination.context.insert(BibEntryModel(id: "bib-1", data: Fixtures.einsteinBibtex, notes: []))
    #expect(try NoteSync.resolveLinks(of: copy, from: payload, in: applyContext(destination)))
    #expect(copy.citations.map(\.id) == ["bib-1"])
  }

  @Test func theEncodingIsDeterministic() throws {
    let (note, _) = try richNote(in: source.context)
    let first = try SyncCoding.encode(NoteSync.payload(of: note))
    // Relationship order isn't stable in SwiftData; the payload must not depend on it.
    note.tags = note.tags.reversed()
    let second = try SyncCoding.encode(NoteSync.payload(of: note))
    #expect(first == second)
  }

  @Test func theFingerprintFollowsSyncedFieldsOnly() throws {
    let (note, _) = try richNote(in: source.context)
    var fingerprint = try NoteSync.fingerprint(of: note)

    func expectChange(_ comment: Comment, _ change: () throws -> Void) throws {
      try change()
      let next = try NoteSync.fingerprint(of: note)
      #expect(next != fingerprint, comment)
      fingerprint = next
    }
    try expectChange("body") { note.markdown.body = "# Edited" }
    try expectChange("bookmark") { note.bookmarked.toggle() }
    try expectChange("subject") { note.subject = nil }
    try expectChange("tags") { note.tags = [] }
    try expectChange("summary") { note.frontMatter.setSummary(body: "New", generationMethod: .localAi) }

    // Per-device and derived fields don't sync, so they mustn't trigger an upload.
    note.lastRead = Date(timeIntervalSince1970: 1)
    note.markdown.preParsedBody = "<p>html</p>"
    note.markdown.plainText = "plain"
    #expect(try NoteSync.fingerprint(of: note) == fingerprint)
  }

  @Test func timesSurviveTheRoundTripToTheMillisecond() {
    let date = Date(timeIntervalSince1970: 1_700_000_000.123_456_789)
    let time = SyncCoding.time(date)
    #expect(time == 1_700_000_000.123)
    #expect(SyncCoding.time(SyncCoding.date(time)) == time)
  }

  // MARK: - Paper

  @Test func aPaperPageRoundTrips() throws {
    let note = NoteModel(id: "note-1")
    source.context.insert(note)
    let page = PaperModel(markup: Data([1, 2, 3]), drawing: Data([4, 5]), pageIndex: 2)
    page.id = "page-1"
    note.paper = [page]
    try source.context.save()
    let payload = PaperSync.payload(of: OwnedPaper(paper: page, note: note))
    #expect(payload.noteID == "note-1")

    destination.context.insert(NoteModel(id: "note-1"))
    #expect(try PaperSync.insert(payload, in: applyContext(destination)) == .applied)
    let copy = try #require(try PaperSync.model(withID: "page-1", in: destination.context))
    #expect(PaperSync.payload(of: copy) == payload)
    #expect(copy.note.paper.count == 1)
  }

  @Test func aPaperPageWaitsForItsNote() throws {
    let payload = PaperPayload(
      id: "page-1", noteID: "missing", pageIndex: 0, drawing: Data(), markup: Data(), ctime: 0, utime: 0)
    #expect(try PaperSync.insert(payload, in: applyContext(destination)) == .deferred)
    let noteDeleted = SyncApplyContext(modelContext: destination.context) { _ in true }
    #expect(try PaperSync.insert(payload, in: noteDeleted) == .skipped)
  }

  @Test func aPaperFingerprintFollowsTheDrawing() throws {
    let note = NoteModel(id: "note-1")
    source.context.insert(note)
    let page = PaperModel(markup: Data([1]), drawing: Data([2]), pageIndex: 0)
    note.paper = [page]
    let owned = OwnedPaper(paper: page, note: note)
    let before = try PaperSync.fingerprint(of: owned)
    page.markup = Data([1, 1])
    #expect(try PaperSync.fingerprint(of: owned) != before)
  }

  // MARK: - Bibliography, PDFs, images

  @Test func aBibEntryRoundTripsWithItsPdf() throws {
    let pdf = PdfModel(id: "pdf-1", data: Fixtures.pdf(pages: 1), fileName: "einstein.pdf")
    let entry = BibEntryModel(id: "bib-1", data: Fixtures.einsteinBibtex, notes: [])
    source.context.insert(pdf)
    source.context.insert(entry)
    entry.attachPdf(pdf)
    try source.context.save()

    _ = try PdfSync.insert(PdfSync.payload(of: pdf), in: applyContext(destination))
    let payload = BibEntrySync.payload(of: entry)
    #expect(try BibEntrySync.insert(payload, in: applyContext(destination)) == .applied)
    let copy = try #require(try BibEntrySync.model(withID: "bib-1", in: destination.context))
    #expect(BibEntrySync.payload(of: copy) == payload)
    #expect(copy.citationKey == "einstein1905")
    #expect(copy.pdf?.id == "pdf-1")
  }

  @Test func aBibEntryWithAKeyAlreadyHereUpdatesThatEntry() throws {
    destination.context.insert(BibEntryModel(id: "local-id", data: Fixtures.einsteinBibtex, notes: []))
    try destination.context.save()
    // Same citation key, different details.
    let edited = Fixtures.einsteinBibtex.replacingOccurrences(of: "Annalen der physik", with: "Annalen der Physik")
    let payload = BibEntryPayload(id: "remote-id", data: edited, ctime: 0, utime: 10, pdfID: nil)
    #expect(try BibEntrySync.insert(payload, in: applyContext(destination)) == .applied)
    try destination.context.save()
    #expect(try destination.count(BibEntryModel.self) == 1)
    #expect(try BibEntrySync.model(withID: "local-id", in: destination.context)?.data == edited)
  }

  @Test func aPdfRoundTrips() throws {
    let pdf = PdfModel(
      id: "pdf-1", data: Fixtures.pdf(pages: 2, title: "Paper"), fileName: "paper.pdf",
      contentHash: "abc")
    source.context.insert(pdf)
    let payload = PdfSync.payload(of: pdf)
    #expect(try PdfSync.insert(payload, in: applyContext(destination)) == .applied)
    let copy = try #require(try PdfSync.model(withID: "pdf-1", in: destination.context))
    #expect(PdfSync.payload(of: copy) == payload)
    #expect(copy.pageCount == 2)
  }

  @Test func anImageRoundTrips() throws {
    let image = ImageModel(
      id: "img-1", name: "diagram",
      prepared: try ImageFormatConverter.prepare(data: Fixtures.image(.png), sourceFormat: .png),
      altText: "A diagram")
    source.context.insert(image)
    let payload = ImageSync.payload(of: image)
    #expect(try ImageSync.insert(payload, in: applyContext(destination)) == .applied)
    let copy = try #require(try ImageSync.model(withID: "img-1", in: destination.context))
    #expect(ImageSync.payload(of: copy) == payload)
    #expect(copy.fsPath == nil)
  }

  @Test func anImageInAnUnknownFormatIsRejected() throws {
    let payload = ImagePayload(
      id: "img", name: nil, data: Data(), format: "jpeg-3000", sourceFormat: "png",
      sourceHash: "", width: nil, height: nil, altText: nil, ctime: 0, utime: 0)
    #expect(throws: ImageSync.UnknownFormat.self) {
      _ = try ImageSync.insert(payload, in: applyContext(destination))
    }
  }

  @Test func blobFingerprintsFollowTheBytes() throws {
    let pdf = PdfModel(id: "pdf-1", data: Fixtures.pdf(pages: 1))
    source.context.insert(pdf)
    let before = try PdfSync.fingerprint(of: pdf)
    pdf.replaceData(Fixtures.pdf(pages: 2))
    #expect(try PdfSync.fingerprint(of: pdf) != before)
  }
}
