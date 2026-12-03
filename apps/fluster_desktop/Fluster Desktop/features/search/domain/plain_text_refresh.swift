//
//  plain_text_refresh.swift
//  Fluster Desktop
//
//  Search matches against each note's stored `plainText`. Before Conundrum honored its compile
//  target, that held rendered HTML, and it's only refreshed when a note is edited. This renders
//  every note's plain text again, once.
//

import ConundrumSwift
import FlusterData
import Foundation
import SwiftData

@MainActor
enum PlainTextRefresh {
  private static let doneKey = "plainTextRefreshedForTargetFixV1"

  static func runIfNeeded(modelContext: ModelContext, uiParams: UiParams) async {
    guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
    guard let notes = try? modelContext.fetch(FetchDescriptor<NoteModel>()) else { return }
    for note in notes {
      try? await note.markdown.parsePlainText(noteId: note.id, uiParams: uiParams)
      // Leave room for the UI between notes.
      await Task.yield()
    }
    try? modelContext.save()
    UserDefaults.standard.set(true, forKey: doneKey)
  }
}
