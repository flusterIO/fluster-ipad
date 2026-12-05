//
//  bib_entry_editing_tests.swift
//  FlusterDataTests
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Editing and deleting bibliography entries")
struct BibEntryEditingTests {
  static let einstein = """
    @article{einstein1905,
      author = {Albert Einstein},
      title = {Zur Elektrodynamik bewegter K{\\"o}rper},
      journal = {Annalen der Physik},
      year = {1905}
    }
    """

  @Test func anEditKeepsTheIdAndCitationKey() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Self.einstein, in: store.context)
    let id = entry.id
    let edited = Self.einstein
      .replacingOccurrences(of: "einstein1905", with: "relativity")
      .replacingOccurrences(of: "{1905}", with: "{1906}")
    let outcome = try entry.applyEdit(edited, in: store.context)
    #expect(entry.id == id)
    #expect(entry.citationKey == "einstein1905")
    #expect(outcome.rejectedCitationKey == "relativity")
    #expect(entry.data.contains("{1906}"))
    #expect(entry.data.contains("@article{einstein1905,"))
  }

  @Test func anEditThatKeepsTheKeyIsApplied() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Self.einstein, in: store.context)
    let outcome = try entry.applyEdit(Self.einstein.replacingOccurrences(of: "{1905}", with: "{1907}"), in: store.context)
    #expect(outcome.rejectedCitationKey == nil)
    #expect(entry.data.contains("{1907}"))
  }

  @Test func emptyAndMultipleEntriesAreRejected() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Self.einstein, in: store.context)
    #expect(throws: BibEntryEditError.empty) { try entry.applyEdit("  \n", in: store.context) }
    let two = Self.einstein + "\n" + Self.einstein.replacingOccurrences(of: "einstein1905", with: "other")
    #expect(throws: BibEntryEditError.multipleEntries(2)) { try entry.applyEdit(two, in: store.context) }
    #expect(entry.data == Self.einstein)
  }

  @Test func replacesOnlyTheHeaderKey() {
    let replaced = BibEntryModel.replacingCitationKey(in: Self.einstein, with: "kept")
    #expect(replaced?.hasPrefix("@article{kept,") == true)
    #expect(replaced?.contains("Albert Einstein") == true)
  }

  @Test func anEntryANoteUsesIsNotDeleted() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Self.einstein, in: store.context)
    let note = NoteModel(markdown: MarkdownNote(body: "As shown in [[cite:einstein1905]]."))
    store.context.insert(note)
    let users = entry.deleteIfUnused(in: store.context)
    #expect(users.count == 1)
    #expect(try BibEntryModel.fetchFirst(citationKey: "einstein1905", in: store.context) != nil)
  }

  @Test func anUnusedEntryIsDeleted() throws {
    let store = try TestStore.inMemory()
    let entry = try BibEntryModel.upsert(data: Self.einstein, in: store.context)
    store.context.insert(NoteModel(markdown: MarkdownNote(body: "Cites [[cite:einstein1905b]] only.")))
    #expect(entry.deleteIfUnused(in: store.context).isEmpty)
    #expect(try BibEntryModel.fetchFirst(citationKey: "einstein1905", in: store.context) == nil)
  }
}
