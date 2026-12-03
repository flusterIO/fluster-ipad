//
//  spotlight_index_coordinator.swift
//  Fluster
//

import CoreSpotlight
import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

/// Keeps notes in the Core Spotlight index (indexed at launch, then shortly after each save) and
/// opens a note when the user picks it in system Spotlight.
private struct SpotlightIndexCoordinator: ViewModifier {
  @Environment(\.modelContext) private var modelContext
  @ObservedObject var appState: AppState
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .editor
  @State private var pendingSync: Task<Void, Never>?

  func body(content: Content) -> some View {
    content
      .task {
        await syncIndex()
      }
      .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
        // Saves come in bursts while typing; index once things settle.
        pendingSync?.cancel()
        pendingSync = Task {
          try? await Task.sleep(for: .seconds(3))
          guard !Task.isCancelled else { return }
          await syncIndex()
        }
      }
      .onContinueUserActivity(CSSearchableItemActionType) { activity in
        guard let noteId = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        else { return }
        appState.setEditingNoteId(editingNoteId: noteId)
        appState.mainView = defaultNoteView.toMainKey()
      }
  }

  private func syncIndex() async {
    do {
      let notes = try modelContext.fetch(FetchDescriptor<NoteModel>())
      await NoteSpotlightIndexer.shared.sync(notes: notes)
    } catch {
      print("Couldn't load notes for Spotlight: \(error.localizedDescription)")
    }
  }
}

extension View {
  /// Keeps the Spotlight index of notes current, and opens notes chosen in Spotlight.
  func indexesNotesInSpotlight(appState: AppState) -> some View {
    modifier(SpotlightIndexCoordinator(appState: appState))
  }
}
