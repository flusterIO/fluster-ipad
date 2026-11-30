//
//  note_model_tests.swift
//  FlusterDataTests
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("NoteModel")
struct NoteModelTests {
  // MARK: - Persistence & lookup

  @Test func roundTripsThroughTheStore() throws {
    let store = try TestStore.inMemory()
    let note = Fixtures.fullyPopulatedNote()
    note.bookmarked = true
    store.context.insert(note)
    try store.context.save()

    let fetched = try #require(NoteModel.fetchFirstById(id: note.id, modelContainer: store.container))
    #expect(fetched.markdown.body == "# Body")
    #expect(fetched.bookmarked)
    #expect(fetched.paper.count == 2)
    #expect(fetched.equations.first?.codeContent.first?.content == "e = m * c**2")
    #expect(fetched.equations.first?.codeContent.first?.equation === fetched.equations.first)
    #expect(fetched.frontMatter.summary?.body == "A summary")
    #expect(fetched.dictionaryEntries.first?.note === fetched)
    #expect(fetched.markdown.toc?.headings.first?.toc === fetched.markdown.toc)
    #expect(NoteModel.count(modelContext: store.context) == 1)
  }

  @Test func fetchFirstByIdReturnsNilForUnknownIds() throws {
    let store = try TestStore.inMemory()
    #expect(NoteModel.fetchFirstById(id: "missing", modelContainer: store.container) == nil)
  }

  @Test func savingTheSameNoteTwiceKeepsOneRow() throws {
    let store = try TestStore.inMemory()
    let note = Fixtures.fullyPopulatedNote()
    store.context.insert(note)
    try store.context.save()
    note.markdown.body = "# Edited"
    store.context.insert(note)
    try store.context.save()

    #expect(try store.count(NoteModel.self) == 1)
    #expect(try store.count(MarkdownNote.self) == 1)
    #expect(try store.all(NoteModel.self).first?.markdown.body == "# Edited")
  }

  // MARK: - Delete rules

  @Test func deletingANoteRemovesEverythingItOwns() throws {
    let store = try TestStore.inMemory()
    let note = Fixtures.fullyPopulatedNote()
    let tag = TagModel(value: "Physics")
    let bib = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    note.tags = [tag]
    note.addCitation(citation: bib, strategy: .userAdded)
    store.context.insert(note)
    try store.context.save()

    store.context.delete(note)
    try store.context.save()

    #expect(try store.count(NoteModel.self) == 0)
    #expect(try store.count(MarkdownNote.self) == 0)
    #expect(try store.count(FrontMatter.self) == 0)
    #expect(try store.count(NoteSummary.self) == 0)
    #expect(try store.count(PaperModel.self) == 0)
    #expect(try store.count(AppSchemaV1.NoteVec3.self) == 0)
    #expect(try store.count(AppSchemaV1.R3AxisData.self) == 0)
    #expect(try store.count(AppSchemaV1.Equation.self) == 0)
    #expect(try store.count(AppSchemaV1.CodeSnippet.self) == 0)
    #expect(try store.count(AppSchemaV1.NoteToc.self) == 0)
    #expect(try store.count(AppSchemaV1.TocHeading.self) == 0)
    #expect(try store.count(DictionaryEntryModel.self) == 0)
    // Shared things outlive the note.
    #expect(try store.count(TagModel.self) == 1)
    #expect(try store.count(BibEntryModel.self) == 1)
    #expect(try store.all(TagModel.self).first?.notes.isEmpty == true)
    #expect(try store.all(BibEntryModel.self).first?.notes.isEmpty == true)
  }

  @Test func removingAPageDeletesOnlyThatPage() throws {
    let store = try TestStore.inMemory()
    let note = Fixtures.fullyPopulatedNote()
    store.context.insert(note)
    try store.context.save()

    note.removePaperByPageIndex(pageIndex: 0, modelContext: store.context)
    try store.context.save()

    #expect(note.paper.map(\.pageIndex) == [1])
    #expect(try store.count(PaperModel.self) == 1)
  }

  // MARK: - Citations

  @Test func citationsAreDedupedByCitationKey() throws {
    let note = NoteModel()
    let first = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    let replacement = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    note.addCitation(citation: first, strategy: .userAdded)
    note.addCitation(citation: replacement, strategy: .fromNoteContent)

    #expect(note.citations.count == 1)
    #expect(note.citations.first === replacement)
    #expect(note.bibEntryStrategyMap["einstein1905"] == .fromNoteContent)
    #expect(note.containsCitation(citation: replacement))

    note.removeCitation(citation: replacement)
    #expect(note.citations.isEmpty)
    #expect(note.bibEntryStrategyMap.isEmpty)
  }

  @Test func reparsingKeepsUserAddedCitationsAndRecomputesTheRest() throws {
    let store = try TestStore.inMemory()
    let userAdded = BibEntryModel(data: Fixtures.einsteinBibtex, notes: [])
    let fromContent = BibEntryModel(data: Fixtures.poundRebkaBibtex, notes: [])
    store.context.insert(userAdded)
    store.context.insert(fromContent)
    let note = NoteModel()
    store.context.insert(note)
    note.addCitation(citation: userAdded, strategy: .userAdded)

    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(citationKeys: ["PoundRebka"]), modelContext: store.context)
    #expect(Set(note.citations.compactMap(\.citationKey)) == ["einstein1905", "PoundRebka"])

    // The note stops citing PoundRebka; the user-added entry stays.
    note.applyMdxParsingResults(results: Fixtures.parsingResult(), modelContext: store.context)
    #expect(note.citations.compactMap(\.citationKey) == ["einstein1905"])
    #expect(note.bibEntryStrategyMap == ["einstein1905": .userAdded])
    try store.context.save()
    #expect(try store.count(BibEntryModel.self) == 2)
  }

  // MARK: - Re-parsing never duplicates

  @Test func reparsingTheSameResultIsIdempotent() throws {
    let store = try TestStore.inMemory()
    let note = NoteModel()
    store.context.insert(note)
    let result = Fixtures.parsingResult(
      summary: "Front matter summary", tags: ["Physics", "Time"],
      dictionary: [("Geodesic", "Shortest path")])

    for _ in 0..<3 {
      note.applyMdxParsingResults(results: result, modelContext: store.context)
      try store.context.save()
    }

    #expect(try store.count(TagModel.self) == 2)
    #expect(try store.count(NoteSummary.self) == 1)
    #expect(try store.count(DictionaryEntryModel.self) == 1)
    #expect(try store.count(FrontMatter.self) == 1)
    #expect(note.tags.count == 2)
  }

  @Test func tagsAreSharedAcrossNotesAndCaseInsensitive() throws {
    let store = try TestStore.inMemory()
    let a = NoteModel()
    let b = NoteModel()
    store.context.insert(a)
    store.context.insert(b)

    a.applyMdxParsingResults(
      results: Fixtures.parsingResult(tags: ["Physics", "physics"]), modelContext: store.context)
    try store.context.save()
    b.applyMdxParsingResults(
      results: Fixtures.parsingResult(tags: ["PHYSICS"]), modelContext: store.context)
    try store.context.save()

    let tags = try store.all(TagModel.self)
    #expect(tags.count == 1)
    #expect(tags.first?.notes.count == 2)
    #expect(a.tags.count == 1)
    #expect(a.tags.first === b.tags.first)
  }

  @Test func initialImportReusesExistingTags() throws {
    let store = try TestStore.inMemory()
    let existing = TagModel(value: "Physics", color: "red")
    store.context.insert(existing)
    try store.context.save()

    let note = NoteModel.fromInitialDataParsingResult(
      data: Fixtures.parsingResult(tags: ["physics", "Time", "time"]), existingTags: [existing],
      existingCitations: [])
    store.context.insert(note)
    try store.context.save()

    #expect(note.tags.count == 2)
    #expect(note.tags.contains { $0 === existing })
    #expect(try store.count(TagModel.self) == 2)
    #expect(existing.color == "red")
  }

  @Test func summaryIsUpdatedInPlace() throws {
    let store = try TestStore.inMemory()
    let note = NoteModel()
    store.context.insert(note)
    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(summary: "First"), modelContext: store.context)
    try store.context.save()
    let summaryId = try #require(note.frontMatter.summary?.id)

    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(summary: "Second"), modelContext: store.context)
    try store.context.save()

    #expect(note.frontMatter.summary?.id == summaryId)
    #expect(note.frontMatter.summary?.body == "Second")
    #expect(try store.count(NoteSummary.self) == 1)
  }

  @Test func aiSummariesNeverReplaceFrontMatterSummaries() {
    let note = NoteModel()
    note.frontMatter.setSummary(body: "Mine", generationMethod: .frontMatter)
    note.frontMatter.applyAIGeneratedSummary(content: "AI", generationMethod: .localAi)
    #expect(note.frontMatter.summary?.body == "Mine")
  }

  @Test func aiSummariesKeepTheirGenerationMethod() {
    let note = NoteModel()
    note.frontMatter.applyAIGeneratedSummary(content: "AI", generationMethod: .localAiManualTrigger)
    #expect(note.frontMatter.summary?.generationMethod == .localAiManualTrigger)
    let id = note.frontMatter.summary?.id
    note.frontMatter.applyAIGeneratedSummary(content: "AI again", generationMethod: .localAi)
    #expect(note.frontMatter.summary?.id == id)
    #expect(note.frontMatter.summary?.body == "AI again")
  }

  @Test func frontMatterFieldsFollowTheLatestParse() throws {
    let store = try TestStore.inMemory()
    let note = NoteModel()
    store.context.insert(note)
    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(title: "Title", userDefinedId: "my-note"),
      modelContext: store.context)
    #expect(note.frontMatter.title == "Title")
    #expect(note.getPreferedTitle() == "Title")
    #expect(note.getEditingNoteId().isUserDefined)
    #expect(note.getEditingNoteId().id == "my-note")
    #expect(note.markdown.preParsedBody == "# Body")
    #expect(note.markdown.isEdited == false)
  }

  // MARK: - Dictionary entries

  @Test func dictionaryEntriesUpdateAndDisappearWithTheNoteContent() throws {
    let store = try TestStore.inMemory()
    let note = NoteModel()
    store.context.insert(note)
    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(dictionary: [("Geodesic", "Old"), ("Metric", "Tensor")]),
      modelContext: store.context)
    try store.context.save()
    let geodesic = try #require(note.dictionaryEntries.first { $0.label == "Geodesic" })
    let geodesicId = geodesic.id
    geodesic.utime = .distantPast

    note.applyMdxParsingResults(
      results: Fixtures.parsingResult(dictionary: [("Geodesic", "New")]), modelContext: store.context)
    try store.context.save()

    let entries = try store.all(DictionaryEntryModel.self)
    #expect(entries.map(\.label) == ["Geodesic"])
    #expect(entries.first?.id == geodesicId)
    #expect(entries.first?.body == "New")
    #expect(entries.first.map { $0.utime > .distantPast } == true)
  }

  @Test func aDictionaryLabelHasOneRowAcrossNotes() throws {
    let store = try TestStore.inMemory()
    let a = NoteModel()
    let b = NoteModel()
    store.context.insert(a)
    store.context.insert(b)
    a.applyMdxParsingResults(
      results: Fixtures.parsingResult(dictionary: [("Geodesic", "From A")]), modelContext: store.context)
    try store.context.save()
    b.applyMdxParsingResults(
      results: Fixtures.parsingResult(dictionary: [("Geodesic", "From B")]), modelContext: store.context)
    try store.context.save()

    let entries = try store.all(DictionaryEntryModel.self)
    #expect(entries.count == 1)
    #expect(entries.first?.body == "From B")
    #expect(entries.first?.note === b)
  }

  // MARK: - Access tracking

  @Test func setLastReadTouchesRelatedModels() {
    let note = NoteModel(subject: SubjectModel(value: "Physics"), topic: TopicModel(value: "Time"))
    let tag = TagModel(value: "gr", lastAccess: .distantPast)
    note.tags = [tag]
    note.utime = .distantPast
    note.subject?.lastAccess = .distantPast

    note.setLastRead()
    #expect(tag.lastAccess > .distantPast)
    #expect(note.subject!.lastAccess > .distantPast)
    #expect(note.utime == .distantPast)

    note.setLastRead(setModified: true)
    #expect(note.utime > .distantPast)
  }

  @Test func preferredTitleFallsBackInOrder() {
    let note = NoteModel()
    #expect(note.getPreferedTitle() == DEFAULT_NOTE_TITLE)
    note.markdown.title = "Markdown title"
    #expect(note.getPreferedTitle() == "Markdown title")
    note.frontMatter.title = "Front matter title"
    #expect(note.getPreferedTitle() == "Front matter title")
  }

  @Test func editingTheBodyMarksTheNoteForReparsing() {
    let markdown = MarkdownNote(body: "a")
    #expect(markdown.isEdited == false)
    markdown.body = "b"
    #expect(markdown.isEdited)
    #expect(markdown.requiresPlainTextUpdate)
  }
}
