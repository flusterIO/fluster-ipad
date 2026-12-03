//
//  recent_notes_dashboard_section_view.swift
//  Fluster
//
//  Created by Andrew on 1/19/26.
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// How many rows each of the dashboard's list cards shows.
let dashboardListLimit = 6

/// The notes read most recently.
struct RecentNotesDashboardSectionView: View {
  private static var descriptor: FetchDescriptor<NoteModel> {
    var descriptor = FetchDescriptor<NoteModel>(
      sortBy: [SortDescriptor(\.lastRead, order: .reverse)])
    descriptor.fetchLimit = dashboardListLimit
    return descriptor
  }
  @Query(RecentNotesDashboardSectionView.descriptor) private var notes: [NoteModel]
  @EnvironmentObject private var appState: AppState
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown

  var body: some View {
    DashboardCard(
      icon: "clock",
      title: "Recent Notes",
      subtitle: "The notes you opened last",
      accessory: { DashboardSeeAllButton { appState.mainView = .search } }
    ) {
      if notes.isEmpty {
        DashboardEmptyState(icon: "text.document", message: "Notes you open will show up here.")
      } else {
        VStack(spacing: 2) {
          ForEach(notes) { note in
            Button(
              action: {
                appState.setEditingNote(editingNote: note)
                appState.mainView = defaultNoteView.toMainKey()
              },
              label: {
                DashboardListRow(
                  icon: "text.document",
                  iconColor: .accentColor,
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

extension NoteModel {
  /// "Subject · Topic" for a dashboard row, or a fallback when the note has neither.
  var dashboardContextLine: String {
    var parts: [String] = []
    if let subject = self.subject?.value { parts.append(subject) }
    if let topic = self.topic?.value { parts.append(topic) }
    return parts.isEmpty ? "No subject or topic" : parts.joined(separator: " · ")
  }
}

#Preview {
  RecentNotesDashboardSectionView()
}
