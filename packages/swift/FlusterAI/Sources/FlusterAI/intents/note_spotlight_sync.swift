//
//  note_spotlight_sync.swift
//  FlusterAI
//
//  Keeps the Spotlight index of notes current, and opens notes the system asks for: a Spotlight
//  result the user picked, or an intent (Siri, Shortcuts) that opens a note. Shared by both apps.
//

import CoreSpotlight
import FlusterData
import SwiftData
import SwiftUI

private struct NoteSpotlightSync: ViewModifier {
  @Environment(\.modelContext) private var modelContext
  let openNote: @MainActor (String) -> Void
  @State private var pendingSync: Task<Void, Never>?

  func body(content: Content) -> some View {
    content
      .task {
        FlusterIntentRouter.shared.setOpenNoteHandler(openNote)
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
        openNote(noteId)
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
  /// Indexes notes in Spotlight (with their App Intents entities), and opens a note with
  /// `openNote` when Spotlight, Siri or Shortcuts asks for one. Apply it once, to the main view.
  public func syncsNotesWithSystem(openNote: @escaping @MainActor (String) -> Void) -> some View {
    modifier(NoteSpotlightSync(openNote: openNote))
  }
}
