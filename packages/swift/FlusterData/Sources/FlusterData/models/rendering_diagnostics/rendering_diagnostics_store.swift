//
//  rendering_diagnostics_store.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import ConundrumSwift
import Foundation
import Observation

/// The rendering problems of each note, from its most recent parse.
///
/// `NoteModel.preParse` and `preParseSync` record every parse here: its warnings when it
/// succeeds, or the error when it fails. Views read `diagnostics(for:)` and update as notes are
/// re-rendered. Not persisted: problems are found again the next time a note renders.
@MainActor
@Observable
public final class RenderingDiagnosticsStore {
  public static let shared = RenderingDiagnosticsStore()

  private var byNote: [String: [RenderingDiagnostic]] = [:]

  public init() {}

  /// The note's problems, most serious first. Empty for `nil` or a note that rendered cleanly.
  public func diagnostics(for noteId: String?) -> [RenderingDiagnostic] {
    guard let noteId else { return [] }
    return byNote[noteId] ?? []
  }

  /// Records a successful parse: its warnings replace the note's previous problems.
  public func record(noteId: String, result: MdxParsingResult) {
    set(noteId: noteId, result.warnings.map { RenderingDiagnostic(conundrumError: $0) })
  }

  /// Records a failed parse. The note's warnings from its last successful parse are kept below the
  /// error, since they usually still apply.
  public func record(noteId: String, error: any Error) {
    let failure = RenderingDiagnostic(error: error)
    let previous = diagnostics(for: noteId).filter { !$0.isFatal }
    set(noteId: noteId, [failure] + previous)
  }

  public func clear(noteId: String) {
    byNote[noteId] = nil
  }

  private func set(noteId: String, _ diagnostics: [RenderingDiagnostic]) {
    let sorted = diagnostics.enumerated()
      .sorted { a, b in
        if a.element.isFatal != b.element.isFatal { return a.element.isFatal }
        if a.element.severity != b.element.severity { return a.element.severity < b.element.severity }
        // Otherwise keep the order Conundrum reported them in (document order).
        return a.offset < b.offset
      }
      .map(\.element)
    // Skip identical results so a re-render while typing doesn't redraw the list.
    guard (byNote[noteId] ?? []) != sorted else { return }
    byNote[noteId] = sorted.isEmpty ? nil : sorted
  }
}
