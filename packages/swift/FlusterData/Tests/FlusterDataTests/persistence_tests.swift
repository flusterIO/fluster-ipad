//
//  persistence_tests.swift
//  FlusterDataTests
//
//  Tests against a real SQLite file, reopened between steps, so they cover
//  what in-memory stores can hide: external storage, unique constraints and
//  relationships surviving a relaunch.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("On-disk persistence")
struct PersistenceTests {
  @Test func noteGraphSurvivesReopening() throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("store.sqlite")
    let noteId: String
    do {
      let store = try TestStore.onDisk(at: url)
      let note = Fixtures.fullyPopulatedNote()
      note.tags = [TagModel(value: "Physics")]
      note.addCitation(
        citation: BibEntryModel(data: Fixtures.einsteinBibtex, notes: []), strategy: .userAdded)
      store.context.insert(note)
      try store.context.save()
      noteId = note.id
    }

    let reopened = try TestStore.onDisk(at: url)
    let note = try #require(NoteModel.fetchFirstById(id: noteId, modelContainer: reopened.container))
    #expect(note.markdown.body == "# Body")
    #expect(note.paper.count == 2)
    #expect(note.tags.map(\.value) == ["Physics"])
    #expect(note.citations.first?.citationKey == "einstein1905")
    #expect(note.bibEntryStrategyMap == ["einstein1905": .userAdded])
    #expect(note.frontMatter.summary?.body == "A summary")
    #expect(note.equations.first?.codeContent.count == 1)
  }

  @Test func largeBinariesRoundTripThroughExternalStorage() throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("store.sqlite")
    // Big enough that SwiftData moves it out of the SQLite row.
    let pdfData = Fixtures.pdf(pages: 200)
    let imageData = Fixtures.image(.png, width: 512, height: 512)
    let longBody = String(repeating: "Gravitational time dilation. ", count: 20_000)
    do {
      let store = try TestStore.onDisk(at: url)
      store.context.insert(PdfModel(data: pdfData, fileName: "big.pdf"))
      try ImageModel.save(data: imageData, sourceFormat: .png, name: "big", in: store.context)
      let note = NoteModel(markdown: MarkdownNote(body: longBody))
      note.markdown.plainText = longBody
      store.context.insert(note)
      try store.context.save()
    }

    let reopened = try TestStore.onDisk(at: url)
    #expect(try reopened.all(PdfModel.self).first?.data == pdfData)
    #expect(try reopened.all(PdfModel.self).first?.pageCount == 200)
    #expect(try ImageModel.lookup("big", in: reopened.context)?.data == imageData)
    let note = try #require(try reopened.all(NoteModel.self).first)
    #expect(note.markdown.body == longBody)
    #expect(note.markdown.plainText == longBody)
  }

  @Test func deletesStickAfterReopening() throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("store.sqlite")
    do {
      let store = try TestStore.onDisk(at: url)
      let note = Fixtures.fullyPopulatedNote()
      store.context.insert(note)
      try store.context.save()
      store.context.delete(note)
      try store.context.save()
    }

    let reopened = try TestStore.onDisk(at: url)
    #expect(try reopened.count(NoteModel.self) == 0)
    #expect(try reopened.count(MarkdownNote.self) == 0)
    #expect(try reopened.count(PaperModel.self) == 0)
    #expect(try reopened.count(FrontMatter.self) == 0)
  }

  @Test func insertingAModelWithAnExistingUniqueIdUpdatesTheRow() throws {
    // `@Attribute(.unique)` makes a second insert with the same id an upsert.
    // This is the safety net if a caller ever re-creates a model instead of
    // fetching it.
    let directory = try TemporaryDirectory()
    let store = try TestStore.onDisk(at: directory.url.appendingPathComponent("store.sqlite"))
    let original = PdfModel(id: "pdf-1", data: Fixtures.pdf(pages: 1), title: "Original")
    store.context.insert(original)
    try store.context.save()

    let recreated = PdfModel(id: "pdf-1", data: Fixtures.pdf(pages: 2), title: "Recreated")
    store.context.insert(recreated)
    try store.context.save()

    let rows = try store.all(PdfModel.self)
    #expect(rows.count == 1)
    #expect(rows.first?.title == "Recreated")
  }

  @Test func savingTheSameEditsRepeatedlyAcrossLaunchesKeepsCountsStable() throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("store.sqlite")
    let result = Fixtures.parsingResult(
      summary: "Summary", tags: ["Physics"], dictionary: [("Geodesic", "Shortest path")])
    var noteId = ""
    for launch in 0..<3 {
      let store = try TestStore.onDisk(at: url)
      let note: NoteModel
      if launch == 0 {
        note = NoteModel()
        store.context.insert(note)
        noteId = note.id
      } else {
        note = try #require(NoteModel.fetchFirstById(id: noteId, modelContainer: store.container))
      }
      note.applyMdxParsingResults(results: result, modelContext: store.context)
      try store.context.save()
    }

    let store = try TestStore.onDisk(at: url)
    #expect(try store.count(NoteModel.self) == 1)
    #expect(try store.count(TagModel.self) == 1)
    #expect(try store.count(NoteSummary.self) == 1)
    #expect(try store.count(DictionaryEntryModel.self) == 1)
  }
}
