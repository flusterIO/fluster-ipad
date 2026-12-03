//
//  bookmarks_dashboard_section_view.swift
//  Fluster
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// The user's bookmarked notes, most recently read first.
struct BookmarksDashboardSectionView: View {
  private static var descriptor: FetchDescriptor<NoteModel> {
    var descriptor = FetchDescriptor<NoteModel>(
      predicate: #Predicate<NoteModel> { $0.bookmarked == true },
      sortBy: [SortDescriptor(\.lastRead, order: .reverse)])
    descriptor.fetchLimit = dashboardListLimit
    return descriptor
  }
  @Query(BookmarksDashboardSectionView.descriptor) private var bookmarked: [NoteModel]
  @EnvironmentObject private var appState: AppState
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown

  var body: some View {
    DashboardCard(
      icon: "bookmark",
      title: "Bookmarks",
      subtitle: "Notes you've saved for later",
      accessory: { DashboardSeeAllButton { appState.mainView = .bookmarks } }
    ) {
      if bookmarked.isEmpty {
        DashboardEmptyState(
          icon: "bookmark", message: "Bookmark a note from its toolbar to keep it here.")
      } else {
        VStack(spacing: 2) {
          ForEach(bookmarked) { note in
            Button(
              action: {
                appState.setEditingNote(editingNote: note)
                appState.mainView = defaultNoteView.toMainKey()
              },
              label: {
                DashboardListRow(
                  icon: "bookmark.fill",
                  iconColor: .pink,
                  subtitle: note.dashboardContextLine,
                  trailing: note.lastRead.toRelativeTimeString(unitsStyle: .short)
                ) {
                  MarkdownTextView(note.getPreferedTitle(), .inlineOnly)
                }
              }
            )
            .buttonStyle(.plain)
          }
        }
      }
    }
  }
}
