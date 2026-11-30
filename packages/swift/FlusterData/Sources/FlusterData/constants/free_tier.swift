//
//  free_tier.swift
//  FlusterData
//
//  The one place the free plan's limits are defined. Both apps ask this type,
//  so the rule can't drift between iPad and desktop.
//

import Foundation
import SwiftData

public enum FreeTier {
  /// Notes a user can keep without a subscription.
  public static let noteLimit = 10

  /// Whether a user with `existingNoteCount` saved notes may create another one.
  public static func canCreateNote(existingNoteCount: Int, isSubscribed: Bool) -> Bool {
    isSubscribed || existingNoteCount < noteLimit
  }

  /// Free notes left before the paywall shows. Never negative.
  public static func remainingNotes(existingNoteCount: Int) -> Int {
    max(noteLimit - existingNoteCount, 0)
  }

  /// Checks against the store, for use right before inserting a note.
  public static func canCreateNote(in modelContext: ModelContext, isSubscribed: Bool) -> Bool {
    if isSubscribed { return true }
    let count = (try? modelContext.fetchCount(FetchDescriptor<NoteModel>())) ?? 0
    return canCreateNote(existingNoteCount: count, isSubscribed: false)
  }
}
