//
//  cloudkit_tests.swift
//  FlusterDataTests
//
//  The CloudKit envelope must resolve every model to one row no matter how
//  many times it is saved.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("CloudKit records")
struct CloudKitTests {
  /// Holds the local models so their relationships (and inverses) behave as they do in the app.
  private let local: TestStore

  init() throws {
    local = try TestStore.inMemory()
  }

  private func payload(_ record: CKModelRecord) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: record.payload) as? [String: Any])
  }

  /// Every record a fully populated note and its neighbours produce.
  private func records(
    note: NoteModel, bib: BibEntryModel, pdf: PdfModel, image: ImageModel, tag: TagModel
  ) throws -> [CKModelRecord] {
    var records: [CKModelRecord] = [
      try note.intoCloudKit(), try note.markdown.intoCloudKit(), try note.frontMatter.intoCloudKit(),
      try note.r3_vec.intoCloudKit(), try note.r3_vec.x.intoCloudKit(), try bib.intoCloudKit(),
      try pdf.intoCloudKit(), try image.intoCloudKit(), try tag.intoCloudKit()
    ]
    records += try note.paper.map { try $0.intoCloudKit() }
    records += try note.equations.map { try $0.intoCloudKit() }
    records += try note.equations.flatMap(\.codeContent).map { try $0.intoCloudKit() }
    records += try note.dictionaryEntries.map { try $0.intoCloudKit() }
    if let summary = note.frontMatter.summary { records.append(try summary.intoCloudKit()) }
    if let toc = note.markdown.toc {
      records.append(try toc.intoCloudKit())
      records += try toc.headings.map { try $0.intoCloudKit() }
    }
    return records
  }

  private func fixtures() throws -> (NoteModel, BibEntryModel, PdfModel, ImageModel, TagModel) {
    let note = Fixtures.fullyPopulatedNote()
    let bib = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [note])
    let pdf = PdfModel(data: Fixtures.pdf(pages: 2))
    bib.pdf = pdf
    let image = ImageModel(
      name: "diagram",
      prepared: try ImageFormatConverter.prepare(data: Fixtures.image(.png), sourceFormat: .png))
    let tag = TagModel(value: "Physics")
    note.tags = [tag]
    local.context.insert(note)
    local.context.insert(bib)
    local.context.insert(pdf)
    local.context.insert(image)
    try local.context.save()
    return (note, bib, pdf, image, tag)
  }

  @Test func everyRecordIdIsStableAcrossConversions() throws {
    let (note, bib, pdf, image, tag) = try fixtures()
    let first = try records(note: note, bib: bib, pdf: pdf, image: image, tag: tag).map(\.recordID)
    let second = try records(note: note, bib: bib, pdf: pdf, image: image, tag: tag).map(\.recordID)
    #expect(first == second)
    #expect(Set(first).count == first.count, "Two models share a record id")
    #expect(first.contains(CKModels.recordID(type: "Note", id: note.id)))
    #expect(first.contains(CKModels.recordID(type: "MarkdownNote", id: note.markdown.id)))
    #expect(first.contains(CKModels.recordID(type: "Tag", id: "Physics")))
  }

  @Test func savingTheSameGraphRepeatedlyNeverDuplicates() throws {
    let store = try TestStore.cloudKitInMemory()
    let (note, bib, pdf, image, tag) = try fixtures()
    let expected = try records(note: note, bib: bib, pdf: pdf, image: image, tag: tag).count

    for _ in 0..<3 {
      try CKModels.upsert(
        try records(note: note, bib: bib, pdf: pdf, image: image, tag: tag), in: store.context)
      try store.context.save()
    }
    #expect(try store.count(CKModelRecord.self) == expected)

    // Editing a model updates its row in place.
    note.markdown.body = "# Edited"
    try CKModels.upsert(
      try records(note: note, bib: bib, pdf: pdf, image: image, tag: tag), in: store.context)
    try store.context.save()
    #expect(try store.count(CKModelRecord.self) == expected)
  }

  @Test func upsertReportsWhatItDid() throws {
    let store = try TestStore.cloudKitInMemory()
    let note = NoteModel()
    #expect(try CKModels.upsert(try note.intoCloudKit(), in: store.context) == .inserted)
    try store.context.save()
    #expect(try CKModels.upsert(try note.intoCloudKit(), in: store.context) == .unchanged)

    note.bookmarked = true
    #expect(try CKModels.upsert(try note.intoCloudKit(), in: store.context) == .updated)
    try store.context.save()

    let stored = try #require(try store.all(CKModelRecord.self).first)
    #expect(try payload(stored)["bookmarked"] as? Bool == true)
  }

  @Test func unchangedSavesDontTouchUpdatedAt() throws {
    let store = try TestStore.cloudKitInMemory()
    let tag = TagModel(value: "Physics")
    try CKModels.upsert(try tag.intoCloudKit(), in: store.context)
    try store.context.save()
    let stored = try #require(try store.all(CKModelRecord.self).first)
    let updatedAt = stored.updatedAt

    try CKModels.upsert(try tag.intoCloudKit(), in: store.context)
    #expect(stored.updatedAt == updatedAt)
    #expect(store.context.hasChanges == false)
  }

  @Test func updatedAtNeverMovesBackwards() throws {
    let store = try TestStore.cloudKitInMemory()
    let newer = Date(timeIntervalSince1970: 2_000)
    let older = Date(timeIntervalSince1970: 1_000)
    try CKModels.upsert(
      CKModelRecord(recordID: "Tag:a", modelType: "Tag", payload: Data("1".utf8), updatedAt: newer),
      in: store.context)
    try CKModels.upsert(
      CKModelRecord(recordID: "Tag:a", modelType: "Tag", payload: Data("2".utf8), updatedAt: older),
      in: store.context)
    let stored = try #require(try store.all(CKModelRecord.self).first)
    #expect(stored.payload == Data("2".utf8))
    #expect(stored.updatedAt == newer)
  }

  @Test func collapsesDuplicatesCloudKitMergedIn() throws {
    let store = try TestStore.cloudKitInMemory()
    // CloudKit-backed stores can't enforce uniqueness, so two devices that
    // inserted the same record offline leave two rows after they sync.
    for (index, time) in [1_000.0, 3_000, 2_000].enumerated() {
      store.context.insert(
        CKModelRecord(
          recordID: "Note:n1", modelType: "Note", payload: Data("\(index)".utf8),
          updatedAt: Date(timeIntervalSince1970: time)))
    }
    store.context.insert(
      CKModelRecord(recordID: "Note:other", modelType: "Note", payload: Data(), updatedAt: .now))
    try store.context.save()

    let result = try CKModels.upsert(
      CKModelRecord(
        recordID: "Note:n1", modelType: "Note", payload: Data("new".utf8),
        updatedAt: Date(timeIntervalSince1970: 4_000)),
      in: store.context)
    try store.context.save()

    #expect(result == .updated)
    let rows = try store.all(CKModelRecord.self).filter { $0.recordID == "Note:n1" }
    #expect(rows.count == 1)
    #expect(rows.first?.payload == Data("new".utf8))
    #expect(try store.count(CKModelRecord.self) == 2)
  }

  @Test func deleteRemovesEveryRowForARecord() throws {
    let store = try TestStore.cloudKitInMemory()
    for _ in 0..<2 {
      store.context.insert(CKModelRecord(recordID: "Tag:x", modelType: "Tag", payload: Data()))
    }
    store.context.insert(CKModelRecord(recordID: "Tag:y", modelType: "Tag", payload: Data()))
    try store.context.save()

    try CKModels.delete(recordID: "Tag:x", in: store.context)
    try store.context.save()
    #expect(try store.all(CKModelRecord.self).map(\.recordID) == ["Tag:y"])
  }

  // MARK: - Payloads

  @Test func payloadsCarryIdsAndRelationships() throws {
    let (note, bib, pdf, image, _) = try fixtures()

    let notePayload = try payload(try note.intoCloudKit())
    #expect(notePayload["id"] as? String == note.id)
    #expect(notePayload["tags"] as? [[String: Any]] != nil)
    let paper = try #require(notePayload["paper"] as? [[String: Any]])
    #expect(Set(paper.compactMap { $0["id"] as? String }) == Set(note.paper.map(\.id)))
    let markdown = try #require(notePayload["markdown"] as? [String: Any])
    #expect(markdown["id"] as? String == note.markdown.id)

    let bibPayload = try payload(try bib.intoCloudKit())
    #expect(bibPayload["pdfID"] as? String == pdf.id)
    #expect(bibPayload["notes"] as? [String] == [note.id])

    let pdfPayload = try payload(try pdf.intoCloudKit())
    #expect(pdfPayload["bibEntryID"] as? String == bib.id)
    #expect(pdfPayload["pageCount"] as? Int == 2)
    #expect((pdfPayload["data"] as? String).flatMap { Data(base64Encoded: $0) } == pdf.data)

    let imagePayload = try payload(try image.intoCloudKit())
    #expect(imagePayload["name"] as? String == "diagram")
    #expect(imagePayload["format"] as? String == "png")
    #expect((imagePayload["data"] as? String).flatMap { Data(base64Encoded: $0) } == image.data)

    let snippet = try #require(note.equations.first?.codeContent.first)
    let snippetPayload = try payload(try snippet.intoCloudKit())
    #expect(snippetPayload["equationID"] as? String == note.equations.first?.id)
  }

  @Test func optionalsEncodeAsNull() throws {
    let pdf = PdfModel(data: Data("not a pdf".utf8))
    let pdfPayload = try payload(try pdf.intoCloudKit())
    #expect(pdfPayload["bibEntryID"] is NSNull)
    #expect(pdfPayload["pageCount"] is NSNull)
  }

  @Test func recordTypesMatchTheirModels() throws {
    let (note, bib, pdf, image, tag) = try fixtures()
    #expect(try note.intoCloudKit().modelType == "Note")
    #expect(try bib.intoCloudKit().modelType == "BibEntry")
    #expect(try pdf.intoCloudKit().modelType == "Pdf")
    #expect(try image.intoCloudKit().modelType == "Image")
    #expect(try tag.intoCloudKit().modelType == "Tag")
  }
}
