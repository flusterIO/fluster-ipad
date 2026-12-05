//
//  bib_entry_deletion.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import SwiftData
import SwiftUI

extension View {
  /// Deletes `target` when it's set, after asking, but only if no note uses it. When notes do, it
  /// says which ones instead, so a citation is never left pointing at nothing. Set `target` from
  /// a context menu or swipe action (`BibEntryDeleteButton`).
  public func bibEntryDeletion(target: Binding<BibEntryModel?>) -> some View {
    modifier(BibEntryDeletionModifier(target: target))
  }
}

/// A Delete… button for an entry's context menu or swipe actions. `delete` should set the target
/// of a `bibEntryDeletion`.
public struct BibEntryDeleteButton: View {
  let delete: () -> Void

  public init(delete: @escaping () -> Void) {
    self.delete = delete
  }

  public var body: some View {
    Button("Delete…", systemImage: "trash", role: .destructive, action: delete)
  }
}

/// An Edit… button for an entry's context menu or swipe actions.
public struct BibEntryEditButton: View {
  let edit: () -> Void

  public init(edit: @escaping () -> Void) {
    self.edit = edit
  }

  public var body: some View {
    Button("Edit…", systemImage: "pencil", action: edit)
  }
}

private struct BibEntryDeletionModifier: ViewModifier {
  @Binding var target: BibEntryModel?
  @State private var users: [NoteModel] = []
  @State private var confirming: BibEntryModel?
  @State private var blocked: BibEntryModel?
  @Environment(\.modelContext) private var modelContext

  func body(content: Content) -> some View {
    content
      .onChange(of: target?.id) {
        guard let entry = target else { return }
        target = nil
        users = entry.referencingNotes(in: modelContext)
        if users.isEmpty {
          confirming = entry
        } else {
          blocked = entry
        }
      }
      .confirmationDialog(
        "Delete \u{201C}\(confirming?.getTitle() ?? "this entry")\u{201D}?",
        isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
        titleVisibility: .visible
      ) {
        Button("Delete Entry", role: .destructive) {
          if let entry = confirming {
            // Checks again: a note may have cited it since.
            users = entry.deleteIfUnused(in: modelContext)
            if !users.isEmpty { blocked = entry }
          }
          confirming = nil
        }
      } message: {
        Text("No notes use it. It's deleted on all your devices.")
      }
      .alert(
        "\u{201C}\(blocked?.getTitle() ?? "This entry")\u{201D} Is in Use",
        isPresented: Binding(get: { blocked != nil }, set: { if !$0 { blocked = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(usedByMessage)
      }
  }

  private var usedByMessage: String {
    let titles = users.prefix(5).map { "\u{201C}\($0.getPreferedTitle())\u{201D}" }
    let more = users.count > 5 ? ", and \(users.count - 5) more" : ""
    let noun = users.count == 1 ? "note uses" : "notes use"
    return
      "\(users.count) \(noun) it: \(titles.joined(separator: ", "))\(more). Remove it from those notes, and their citations of it, to delete it."
  }
}
