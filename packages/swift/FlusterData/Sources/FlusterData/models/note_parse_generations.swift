//
//  note_parse_generations.swift
//  FlusterData
//
//  Created by Andrew on 12/1/26.
//

/// Orders a note's parses. `NoteModel.preParse` runs each parse detached, so they can finish out
/// of order; a result is applied only when no later-started parse has been applied already.
@MainActor
enum NoteParseGenerations {
  private static var started: [String: UInt64] = [:]
  private static var applied: [String: UInt64] = [:]

  /// Call when a parse starts. Returns its generation.
  static func begin(noteId: String) -> UInt64 {
    let generation = (started[noteId] ?? 0) + 1
    started[noteId] = generation
    return generation
  }

  /// True if no parse started after `generation` has been applied. Unlike `shouldApply`, records
  /// nothing: for a parse that failed, whose error is worth showing but which applies no result.
  static func isLatest(noteId: String, generation: UInt64) -> Bool {
    generation > (applied[noteId] ?? 0)
  }

  /// Call when a parse finishes. True if its result should be applied (and records that it was).
  static func shouldApply(noteId: String, generation: UInt64) -> Bool {
    guard generation > (applied[noteId] ?? 0) else { return false }
    applied[noteId] = generation
    return true
  }
}
