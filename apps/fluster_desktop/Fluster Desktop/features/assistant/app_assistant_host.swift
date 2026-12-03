//
//  app_assistant_host.swift
//  Fluster
//
//  Connects the FlusterAI assistant to the app: the note store, the open note, navigation, and
//  note creation (which respects the free tier, like the Create Note page).
//

import AppKit
import ConundrumSwift
import FlusterAI
import FlusterData
import Foundation
import SwiftData
import SwiftUI

enum AssistantHostError: LocalizedError {
  case freeTierLimit

  var errorDescription: String? {
    switch self {
      case .freeTierLimit:
        return "The free plan's note limit has been reached. Upgrade to Fluster Pro to create more notes."
    }
  }
}

@MainActor
final class AppAssistantHost: FlusterAssistantHost {
  let modelContext: ModelContext
  private let appState: AppState
  private let isSubscribed: () -> Bool
  /// For pages that aren't a note (the chat page): whether the note open in the editor counts as
  /// open. Nil means only a note shown on screen counts, as in the assistant panel.
  private let includesEditingNote: (() -> Bool)?

  init(
    modelContext: ModelContext, appState: AppState, isSubscribed: @escaping () -> Bool,
    includesEditingNote: (() -> Bool)? = nil
  ) {
    self.modelContext = modelContext
    self.appState = appState
    self.isSubscribed = isSubscribed
    self.includesEditingNote = includesEditingNote
  }

  var focusedNoteId: String? {
    if let includesEditingNote {
      return includesEditingNote() ? appState.editingNoteId : nil
    }
    // Only a note that's actually on screen counts as open.
    switch appState.mainView {
      case .noteEditingPage, .noteViewMdx, .paper, .editingNoteBibliography, .editingNoteDetails:
        return appState.editingNoteId
      default:
        return nil
    }
  }

  func openNote(id: String) {
    appState.setEditingNoteId(editingNoteId: id)
    appState.mainView = defaultNoteView.toMainKey()
  }

  func createNote(markdown: String) async throws -> String {
    guard FreeTier.canCreateNote(in: modelContext, isSubscribed: isSubscribed()) else {
      throw AssistantHostError.freeTierLimit
    }
    let note = NoteModel.fromNoteBody(noteBody: markdown)
    try await note.preParse(modelContext: modelContext, uiParams: uiParams)
    modelContext.insert(note)
    try modelContext.save()
    openNote(id: note.id)
    return note.id
  }

  // MARK: - Settings

  private var defaultNoteView: DefaultNoteView {
    UserDefaults.standard.string(forKey: AppStorageKeys.defaultNoteView.rawValue)
      .flatMap(DefaultNoteView.init(rawValue:)) ?? .editor
  }

  private var uiParams: UiParams {
    let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return UIParamsProvider().toParams(colorScheme: dark ? .dark : .light)
  }
}
