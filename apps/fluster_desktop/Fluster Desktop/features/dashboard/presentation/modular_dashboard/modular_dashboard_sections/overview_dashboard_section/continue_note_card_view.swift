//
//  continue_note_card_view.swift
//  Fluster
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// The note read most recently, one click from where the user left off.
struct ContinueNoteCardView: View {
  let note: NoteModel
  @EnvironmentObject private var appState: AppState
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown

  var body: some View {
    DashboardCard(icon: "arrow.uturn.forward", title: "Pick up where you left off") {
      HStack(alignment: .center, spacing: 16) {
        Image(systemName: "book.pages")
          .font(.system(size: 26, weight: .medium))
          .foregroundStyle(.white)
          .frame(width: 56, height: 56)
          .background(
            RoundedRectangle(cornerRadius: 14)
              .fill(Color.accentColor.gradient)
          )
        VStack(alignment: .leading, spacing: 6) {
          MarkdownTextView(note.getPreferedTitle(), .inlineOnly)
            .font(.title2)
            .fontWeight(.semibold)
            .lineLimit(1)
          if let summary = note.frontMatter.summary, !summary.body.isEmpty {
            MarkdownTextView(summary.body, .inlineOnly)
              .font(.callout)
              .foregroundStyle(.secondary)
              .lineLimit(2)
          }
          HStack(spacing: 8) {
            if let subject = note.subject {
              DashboardChip(text: subject.value, color: AutoTaggableType.subject.taggableColor())
            }
            if let topic = note.topic {
              DashboardChip(text: topic.value, color: AutoTaggableType.topic.taggableColor())
            }
            Text("Edited \(note.utime.toRelativeTimeString(unitsStyle: .full))")
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        Spacer(minLength: 16)
        VStack(spacing: 8) {
          Button(
            action: { open(in: defaultNoteView.toMainKey()) },
            label: {
              Label("Open", systemImage: "arrow.up.forward.app")
                .frame(width: 84)
            }
          )
          .buttonStyle(.glassProminent)
          Button(
            action: { open(in: .noteEditingPage) },
            label: {
              Label("Edit", systemImage: "pencil")
                .frame(width: 84)
            }
          )
          .buttonStyle(.glass)
        }
        .controlSize(.large)
      }
      .frame(maxHeight: .infinity, alignment: .center)
    }
  }

  private func open(in view: MainViewKey) {
    appState.setEditingNote(editingNote: note)
    appState.mainView = view
  }
}
