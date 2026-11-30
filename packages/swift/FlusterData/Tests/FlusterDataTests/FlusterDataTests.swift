//
//  FlusterDataTests.swift
//  FlusterDataTests
//
//  Schema-level checks: the container builds, every model is registered, and
//  every model has a stable identity.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Schema")
struct SchemaTests {
  @Test func containerBuildsWithTheMigrationPlan() throws {
    _ = try TestStore.inMemory()
  }

  @Test func versionAndMigrationPlanAgree() {
    #expect(AppSchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
    #expect(AppDataMigrationPlan.schemas.count == 1)
    #expect(
      AppDataMigrationPlan.schemas.first.map { ObjectIdentifier($0) }
        == ObjectIdentifier(AppSchemaV1.self))
  }

  @Test func everyModelIsInTheSchema() {
    // Includes models only reachable through relationships, so a model that
    // silently drops out of the graph is caught here.
    let names = Set(Schema(AppSchemaV1.models).entities.map(\.name))
    let expected: Set<String> = [
      "NoteModel", "BibEntryModel", "AutoTaggable", "NoteSummary", "FrontMatter", "Equation",
      "CodeSnippet", "PdfModel", "ImageModel", "TagModel", "SubjectModel", "TopicModel",
      "MarkdownNote", "NoteToc", "TocHeading", "PaperModel", "NoteVec3", "R3AxisData",
      "DictionaryEntryModel", "FormattedCitation"
    ]
    #expect(expected.subtracting(names).isEmpty, "Missing from schema: \(expected.subtracting(names))")
  }

  @Test func everyNestedModelGetsADistinctStableId() {
    let a = Fixtures.fullyPopulatedNote()
    let b = Fixtures.fullyPopulatedNote()
    let idsA = [
      a.id, a.markdown.id, a.frontMatter.id, a.frontMatter.summary!.id, a.r3_vec.id, a.r3_vec.x.id,
      a.paper[0].id, a.equations[0].id, a.equations[0].codeContent[0].id, a.markdown.toc!.id,
      a.markdown.toc!.headings[0].id
    ]
    let idsB = [
      b.id, b.markdown.id, b.frontMatter.id, b.frontMatter.summary!.id, b.r3_vec.id, b.r3_vec.x.id,
      b.paper[0].id, b.equations[0].id, b.equations[0].codeContent[0].id, b.markdown.toc!.id,
      b.markdown.toc!.headings[0].id
    ]
    #expect(idsA.allSatisfy { !$0.isEmpty })
    #expect(Set(idsA).count == idsA.count)
    #expect(Set(idsA).isDisjoint(with: Set(idsB)))
    // Reading an id twice never changes it.
    #expect(a.markdown.id == a.markdown.id)
  }

  @Test func idsSurviveASave() throws {
    let store = try TestStore.inMemory()
    let note = Fixtures.fullyPopulatedNote()
    let markdownId = note.markdown.id
    let paperIds = Set(note.paper.map(\.id))
    store.context.insert(note)
    try store.context.save()

    let fetched = try #require(try store.all(NoteModel.self).first)
    #expect(fetched.markdown.id == markdownId)
    #expect(Set(fetched.paper.map(\.id)) == paperIds)
  }
}
