//
//  note_intents.swift
//  FlusterAI
//
//  The note actions Fluster offers Siri, Shortcuts and Spotlight. Each app lists the common ones as
//  App Shortcuts (`FlusterShortcuts`), so they work by voice without any setup.
//

import AppIntents
import FlusterData
import Foundation
import SwiftData

/// Includes this package's intents and entities in an app. Each app's own `AppIntentsPackage`
/// lists this type.
public struct FlusterAIAppIntents: AppIntentsPackage {}

// MARK: - Open

public struct OpenNoteIntent: OpenIntent {
  public static let title: LocalizedStringResource = "Open Note"
  public static let description = IntentDescription("Opens a note in Fluster.")

  @Parameter(title: "Note")
  public var target: NoteEntity

  public init() {}

  public init(note: NoteEntity) {
    self.target = note
  }

  @MainActor
  public func perform() async throws -> some IntentResult {
    FlusterIntentRouter.shared.openNote(id: target.id)
    return .result()
  }
}

// MARK: - Create

public struct CreateNoteIntent: AppIntent {
  public static let title: LocalizedStringResource = "Create Note"
  public static let description = IntentDescription(
    "Creates a note in Fluster with a title and, optionally, some text.")

  @Parameter(title: "Title")
  public var noteTitle: String

  @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
  public var text: String?

  public static var parameterSummary: some ParameterSummary {
    Summary("Create a note titled \(\.$noteTitle)") {
      \.$text
    }
  }

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult & ReturnsValue<NoteEntity> & ProvidesDialog {
    let context = try FlusterIntentStore.context
    let isSubscribed = await FlusterIntentStore.isSubscribed()
    guard FreeTier.canCreateNote(in: context, isSubscribed: isSubscribed) else {
      throw FlusterIntentError.freeTierLimit
    }
    let title = noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    var body = "# \(title)\n"
    if let text, !text.isEmpty {
      body += "\n\(text)\n"
    }
    // Parsed when it's first opened, like notes made on the Create Note page.
    let note = NoteModel.fromNoteBody(noteBody: body)
    context.insert(note)
    try context.save()
    return .result(value: NoteEntity(note: note), dialog: "Created “\(title)” in Fluster.")
  }
}

// MARK: - Search

public struct SearchNotesIntent: AppIntent {
  public static let title: LocalizedStringResource = "Search Notes"
  public static let description = IntentDescription(
    "Finds notes whose title, tags, subject, topic or text contain the search text.")

  @Parameter(title: "Search Text")
  public var query: String

  public static var parameterSummary: some ParameterSummary {
    Summary("Search notes for \(\.$query)")
  }

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult & ReturnsValue<[NoteEntity]> & ProvidesDialog {
    let notes = try NoteEntityQuery.search(query).map(NoteEntity.init(note:))
    let dialog: IntentDialog =
      switch notes.count {
        case 0: "No notes match “\(query)”."
        case 1: "Found one note: \(notes[0].title)."
        default: "Found \(notes.count) notes matching “\(query)”."
      }
    return .result(value: notes, dialog: dialog)
  }
}

// MARK: - Read

public struct GetNoteTextIntent: AppIntent {
  public static let title: LocalizedStringResource = "Get Note Text"
  public static let description = IntentDescription(
    "Gets a note's text, as written in Fluster (Markdown and Conundrum).")

  @Parameter(title: "Note")
  public var note: NoteEntity

  public static var parameterSummary: some ParameterSummary {
    Summary("Get the text of \(\.$note)")
  }

  public init() {}

  @MainActor
  public func perform() async throws -> some IntentResult & ReturnsValue<String> {
    let id = note.id
    let notes = try FlusterIntentStore.context.fetch(
      FetchDescriptor<NoteModel>(predicate: #Predicate { $0.id == id }))
    guard let model = notes.first else {
      throw FlusterIntentError.noteNotFound
    }
    return .result(value: model.markdown.body)
  }
}
