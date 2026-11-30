//
//  free_tier_tests.swift
//  FlusterDataTests
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Free tier")
struct FreeTierTests {
  @Test func theFirstTenNotesAreFree() {
    #expect(FreeTier.noteLimit == 10)
    for count in 0..<10 {
      #expect(FreeTier.canCreateNote(existingNoteCount: count, isSubscribed: false))
    }
  }

  @Test(arguments: [10, 11, 500])
  func theEleventhNoteNeedsASubscription(count: Int) {
    #expect(FreeTier.canCreateNote(existingNoteCount: count, isSubscribed: false) == false)
  }

  @Test(arguments: [0, 10, 10_000])
  func subscribersAreNeverLimited(count: Int) {
    #expect(FreeTier.canCreateNote(existingNoteCount: count, isSubscribed: true))
  }

  @Test func remainingNotesCountsDownAndStopsAtZero() {
    #expect(FreeTier.remainingNotes(existingNoteCount: 0) == 10)
    #expect(FreeTier.remainingNotes(existingNoteCount: 7) == 3)
    #expect(FreeTier.remainingNotes(existingNoteCount: 10) == 0)
    #expect(FreeTier.remainingNotes(existingNoteCount: 42) == 0)
  }

  @Test func checksTheStoreBeforeInserting() throws {
    let store = try TestStore.inMemory()
    for _ in 0..<9 { store.context.insert(NoteModel()) }
    try store.context.save()
    #expect(FreeTier.canCreateNote(in: store.context, isSubscribed: false))

    store.context.insert(NoteModel())
    try store.context.save()
    #expect(FreeTier.canCreateNote(in: store.context, isSubscribed: false) == false)
    #expect(FreeTier.canCreateNote(in: store.context, isSubscribed: true))
  }

  @Test func deletingANoteFreesASlot() throws {
    let store = try TestStore.inMemory()
    let notes = (0..<10).map { _ in NoteModel() }
    notes.forEach(store.context.insert)
    try store.context.save()
    #expect(FreeTier.canCreateNote(in: store.context, isSubscribed: false) == false)

    store.context.delete(notes[0])
    try store.context.save()
    #expect(FreeTier.canCreateNote(in: store.context, isSubscribed: false))
  }
}
