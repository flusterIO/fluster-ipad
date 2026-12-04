//
//  note_insertion_center.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import Foundation
import Observation
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Sends text from elsewhere in the app (a quote from a PDF, say) into the note being edited.
///
/// Editors register with `.acceptsNoteInsertions(noteId:placement:insert:)` while they're on
/// screen; the most recently shown one receives the text. With no editor on screen, the text is
/// copied instead, so it can be pasted.
@MainActor
@Observable
public final class NoteInsertionCenter {
  public static let shared = NoteInsertionCenter()

  /// Where an editor puts inserted text.
  public enum Placement: Sendable {
    /// At the cursor (replacing any selection), separated from the text around it by blank lines.
    case cursor
    /// At the end of the note. For editors that can't report their cursor (Helix).
    case end
  }

  /// What happened to inserted text.
  public enum Outcome: Sendable, Equatable {
    case insertedAtCursor
    case appended
    /// No editor was on screen: the text is on the clipboard.
    case copied
  }

  private struct Target {
    let id: UUID
    let noteId: String
    let placement: Placement
    let insert: @MainActor (String) -> Void
  }

  private var targets: [Target] = []

  public init() {}

  /// True when an editor is on screen to receive text.
  public var hasEditor: Bool { !targets.isEmpty }

  /// The note in the editor on screen, if any.
  public var activeNoteId: String? { targets.last?.noteId }

  /// Sends a block of text (Conundrum source) to the editor on screen, or copies it.
  @discardableResult
  public func insert(_ text: String) -> Outcome {
    guard let target = targets.last else {
      Self.copyToClipboard(text)
      return .copied
    }
    target.insert(text)
    return target.placement == .cursor ? .insertedAtCursor : .appended
  }

  func register(noteId: String, placement: Placement, insert: @escaping @MainActor (String) -> Void)
    -> UUID
  {
    let id = UUID()
    targets.append(Target(id: id, noteId: noteId, placement: placement, insert: insert))
    return id
  }

  func unregister(_ id: UUID) {
    targets.removeAll { $0.id == id }
  }

  /// Appends a block to a note's source, separated by a blank line. For `.end` editors.
  public static func appending(_ block: String, to source: String) -> String {
    let trimmed = source.replacingOccurrences(
      of: #"\s+$"#, with: "", options: .regularExpression)
    return trimmed.isEmpty ? block + "\n" : trimmed + "\n\n" + block + "\n"
  }

  public static func copyToClipboard(_ text: String) {
    #if os(macOS)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #else
      UIPasteboard.general.string = text
    #endif
  }

  /// JavaScript that inserts `text` as a block at the cursor of the webview code editor
  /// (`code_editor.tsx` listens for `insert-editor-block`).
  public static func webviewInsertScript(_ text: String) -> String {
    let encoded =
      (try? JSONEncoder().encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    return "window.dispatchEvent(new CustomEvent(\"insert-editor-block\", { detail: \(encoded) }));"
  }
}

extension View {
  /// Lets the rest of the app insert text into this editor (see `NoteInsertionCenter`) while it's
  /// on screen.
  ///
  /// - Parameters:
  ///   - noteId: The note being edited. `nil` registers nothing.
  ///   - placement: Where this editor puts the text.
  ///   - insert: Puts a block of Conundrum source into the editor.
  public func acceptsNoteInsertions(
    noteId: String?, placement: NoteInsertionCenter.Placement,
    insert: @escaping @MainActor (String) -> Void
  ) -> some View {
    modifier(NoteInsertionTargetModifier(noteId: noteId, placement: placement, insert: insert))
  }
}

private struct NoteInsertionTargetModifier: ViewModifier {
  let noteId: String?
  let placement: NoteInsertionCenter.Placement
  let insert: @MainActor (String) -> Void
  @State private var registration: UUID?

  func body(content: Content) -> some View {
    content
      .onAppear { register() }
      .onDisappear { unregister() }
      .onChange(of: noteId) {
        unregister()
        register()
      }
  }

  private func register() {
    guard registration == nil, let noteId else { return }
    registration = NoteInsertionCenter.shared.register(
      noteId: noteId, placement: placement, insert: insert)
  }

  private func unregister() {
    if let registration {
      NoteInsertionCenter.shared.unregister(registration)
    }
    registration = nil
  }
}
