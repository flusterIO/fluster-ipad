//
//  note_entity_query.swift
//  FlusterAI
//
//  How the system looks notes up: by id (from Spotlight or a saved shortcut), by text (Siri and
//  Shortcuts' search), and the suggestions Shortcuts and Siri offer (recently used notes).
//

import AppIntents
import FlusterData
import Foundation
import SwiftData

public struct NoteEntityQuery: EntityStringQuery {
  /// The most notes a text search returns.
  static let maxResults = 50

  public init() {}

  @MainActor
  public func entities(for identifiers: [NoteEntity.ID]) async throws -> [NoteEntity] {
    let ids = identifiers
    let notes = try FlusterIntentStore.context.fetch(
      FetchDescriptor<NoteModel>(predicate: #Predicate { ids.contains($0.id) }))
    // In the order asked for.
    let byId = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return ids.compactMap { byId[$0] }.map(NoteEntity.init(note:))
  }

  @MainActor
  public func suggestedEntities() async throws -> [NoteEntity] {
    var descriptor = FetchDescriptor<NoteModel>(sortBy: [SortDescriptor(\.lastRead, order: .reverse)])
    descriptor.fetchLimit = 20
    return try FlusterIntentStore.context.fetch(descriptor).map(NoteEntity.init(note:))
  }

  @MainActor
  public func entities(matching string: String) async throws -> [NoteEntity] {
    try Self.search(string).map(NoteEntity.init(note:))
  }

  /// Notes whose title, tags, subject, topic or text contain `query`, titles first, most recently
  /// edited first within each group.
  @MainActor
  static func search(_ query: String) throws -> [NoteModel] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let notes = try FlusterIntentStore.context.fetch(
      FetchDescriptor<NoteModel>(sortBy: [SortDescriptor(\.utime, order: .reverse)]))
    if query.isEmpty { return Array(notes.prefix(maxResults)) }
    var titleMatches: [NoteModel] = []
    var otherMatches: [NoteModel] = []
    for note in notes {
      if note.getPreferedTitle().localizedCaseInsensitiveContains(query) {
        titleMatches.append(note)
      } else if note.tags.contains(where: { $0.value.localizedCaseInsensitiveContains(query) })
        || note.subject?.value.localizedCaseInsensitiveContains(query) == true
        || note.topic?.value.localizedCaseInsensitiveContains(query) == true
        || note.markdown.body.localizedCaseInsensitiveContains(query)
      {
        otherMatches.append(note)
      }
    }
    return Array((titleMatches + otherMatches).prefix(maxResults))
  }
}
