//
//  note_entity.swift
//  FlusterAI
//
//  Notes as App Intents entities, so Siri, Shortcuts, Spotlight and Apple Intelligence can find,
//  show and act on them. Each note's Core Spotlight item (see `NoteSpotlightIndexer`) is
//  associated with its entity, which is what lets the system's semantic search and Siri treat a
//  Spotlight result and a note in an intent as the same thing.
//

import AppIntents
import CoreSpotlight
import FlusterData
import Foundation
import SwiftData
import UniformTypeIdentifiers

public struct NoteEntity: IndexedEntity {
  public static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: "Note", numericFormat: "\(placeholder: .int) notes")
  public static let defaultQuery = NoteEntityQuery()

  public let id: String

  @Property(title: "Title")
  public var title: String

  @Property(title: "Summary")
  public var summary: String?

  @Property(title: "Tags")
  public var tags: [String]

  @Property(title: "Subject")
  public var subject: String?

  @Property(title: "Topic")
  public var topic: String?

  @Property(title: "Created")
  public var created: Date

  @Property(title: "Modified")
  public var modified: Date

  public var displayRepresentation: DisplayRepresentation {
    if let summary, !summary.isEmpty {
      return DisplayRepresentation(
        title: "\(title)", subtitle: "\(summary)", image: .init(systemName: "doc.text"))
    }
    return DisplayRepresentation(title: "\(title)", image: .init(systemName: "doc.text"))
  }

  /// The entity's own Spotlight attributes. Notes are indexed with their full text by
  /// `NoteSpotlightIndexer`, which associates its items with these entities.
  public var attributeSet: CSSearchableItemAttributeSet {
    let attributes = CSSearchableItemAttributeSet(contentType: .text)
    attributes.title = title
    attributes.displayName = title
    attributes.contentDescription = summary
    attributes.keywords = tags + [subject, topic].compactMap { $0 }
    attributes.contentCreationDate = created
    attributes.contentModificationDate = modified
    return attributes
  }

  @MainActor
  public init(note: NoteModel) {
    self.id = note.id
    self.title = note.getPreferedTitle()
    let summary = note.frontMatter.summary?.body
    self.summary = (summary?.isEmpty ?? true) ? nil : summary
    self.tags = note.tags.map(\.value)
    self.subject = note.subject?.value
    self.topic = note.topic?.value
    self.created = note.ctime
    self.modified = note.utime
  }
}
