//
//  note_search_result_item_view.swift
//  Fluster
//
//  Created by Andrew on 1/19/26.
//

import FlusterData
import FlusterSwift
import SwiftUI

/// One note in a list of search results. Clicking it opens the note in the default note view;
/// its subject and topic chips open those searches instead.
struct NoteSearchResultItemView: View {
  let item: NoteModel
  @Binding var searchByTopic: TopicModel?
  @Binding var searchBySubject: SubjectModel?
  let dismissOnNavigate: Bool
  /// When set, the passage of the note matching this text is shown, highlighted, in place of the
  /// note's summary.
  var highlight: String? = nil
  @EnvironmentObject private var appState: AppState
  @Environment(\.dismiss) private var dismiss
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown
  @State private var hovering = false

  private var snippet: AttributedString? {
    guard let highlight else { return nil }
    return SearchSnippet.make(
      from: item.markdown.plainText ?? item.markdown.body, matching: highlight)
  }

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: "text.document")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 34, height: 34)
        .background(
          RoundedRectangle(cornerRadius: 9)
            .fill(Color.accentColor.gradient)
        )
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          MarkdownTextView(item.getPreferedTitle(), .inlineOnly)
            .font(.title3)
            .fontWeight(.semibold)
            .lineLimit(1)
          if item.bookmarked {
            Image(systemName: "bookmark.fill")
              .font(.caption)
              .foregroundStyle(.pink)
              .accessibilityLabel("Bookmarked")
          }
          Spacer(minLength: 0)
        }
        if let snippet {
          Text(snippet)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(3)
        } else if let summary = item.frontMatter.summary?.body, !summary.isEmpty {
          MarkdownTextView(summary, .full)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(3)
        }
        NoteDashboardBottomRow(
          item: item, searchBySubject: $searchBySubject, searchByTopic: $searchByTopic)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .glassEffect(in: .rect(cornerRadius: DashboardLayout.cornerRadius))
    .overlay(
      RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius)
        .strokeBorder(Color.accentColor.opacity(hovering ? 0.55 : 0), lineWidth: 1.5)
    )
    .contentShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius))
    .onHover { hovering = $0 }
    .animation(.easeOut(duration: 0.12), value: hovering)
    .onTapGesture {
      appState.setEditingNote(editingNote: item)
      appState.mainView = defaultNoteView.toMainKey()
      if dismissOnNavigate {
        dismiss()
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isButton)
  }
}

#Preview {
  NoteSearchResultItemView(
    item: NoteModel.fromNoteBody(noteBody: "# My Note"),
    searchByTopic: .constant(nil),
    searchBySubject: .constant(nil),
    dismissOnNavigate: true
  )
}
