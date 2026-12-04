//
//  spotlight_index_coordinator.swift
//  Fluster
//

import FlusterAI
import FlusterData
import SwiftUI

extension View {
  /// Keeps the Spotlight index of notes current, and opens notes chosen in Spotlight or opened by
  /// Siri and Shortcuts (see `syncsNotesWithSystem` in FlusterAI).
  func indexesNotesInSpotlight(appState: AppState) -> some View {
    syncsNotesWithSystem { noteId in
      let defaultNoteView =
        UserDefaults.standard.string(forKey: AppStorageKeys.defaultNoteView.rawValue)
        .flatMap(DefaultNoteView.init(rawValue:)) ?? .editor
      appState.setEditingNoteId(editingNoteId: noteId)
      appState.mainView = defaultNoteView.toMainKey()
    }
  }
}
