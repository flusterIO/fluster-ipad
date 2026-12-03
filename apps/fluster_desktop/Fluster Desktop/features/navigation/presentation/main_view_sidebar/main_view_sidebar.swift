//
//  main_view_sidebar.swift
//  fluster_desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

/// The app's sidebar: a native macOS source list, so selection uses the system accent color,
/// rows respond to the arrow keys, and sections collapse with the standard disclosure control.
struct MainViewSidebar: View {
  @AppStorage(AppStorageKeys.flusterSidebarSectionOpen.rawValue) private
    var flusterSidebarSectionOpen = true
  @AppStorage(AppStorageKeys.noteSidebarSectionOpen.rawValue) private
    var noteSidebarSectionOpen = true
  @AppStorage(AppStorageKeys.globalSectionOpen.rawValue) private
    var globalSectionOpen = true
  @EnvironmentObject private var appState: AppState
  @Query(filter: #Predicate<NoteModel> { $0.bookmarked == true }) private var bookmarked:
    [NoteModel]
  @Query private var bibEntries: [BibEntryModel]

  /// The sidebar's selection is the main view. Choosing a row also leaves any page pushed on top
  /// of it from the command palette, as the sidebar always has.
  private var selection: Binding<MainViewKey?> {
    Binding(
      get: { appState.mainView },
      set: { newValue in
        guard let newValue else { return }
        appState.mainView = newValue
        if !appState.commandPaletteNavigation.isEmpty {
          appState.commandPaletteNavigation.removeLast(appState.commandPaletteNavigation.count)
        }
      }
    )
  }

  var body: some View {
    List(selection: selection) {
      CollapsableSidebarSection(
        open: $noteSidebarSectionOpen,
        items: noteSideBarItems,
        title: "Note",
        header: {
          SidebarEditingNoteView(editingNoteId: appState.editingNoteId)
        }
      )
      CollapsableSidebarSection(
        open: $flusterSidebarSectionOpen,
        items: availableMainSidebarItems,
        title: "Fluster"
      )
      CollapsableSidebarSection(
        open: $globalSectionOpen,
        items: globalSearchSidebarItems,
        title: "Library",
        badges: [.bookmarks: bookmarked.count, .globalBibliography: bibEntries.count]
      )
    }
    .listStyle(.sidebar)
    .navigationTitle("Fluster")
    .navigationSplitViewColumnWidth(min: 190, ideal: 220)
  }
}

/// The Fluster section's rows; Chat needs macOS 27.
private var availableMainSidebarItems: [SidebarItem] {
  if #available(macOS 27.0, *) { return mainSidebarItems }
  return mainSidebarItems.filter { $0.id != .chat }
}

/// The note the Note section's pages act on, so it's clear which note "Editor" or "Paper" opens.
private struct SidebarEditingNoteView: View {
  @Query private var notes: [NoteModel]

  init(editingNoteId: String?) {
    if let id = editingNoteId {
      _notes = Query(filter: #Predicate<NoteModel> { $0.id == id })
    } else {
      _notes = Query(filter: #Predicate<NoteModel> { _ in false })
    }
  }

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: notes.first?.bookmarked == true ? "bookmark.fill" : "doc.text")
        .foregroundStyle(notes.first == nil ? Color.secondary : Color.accentColor)
        .frame(width: 16)
      if let note = notes.first {
        MarkdownTextView(note.getPreferedTitle(), .inlineOnly)
          .font(.callout)
          .fontWeight(.medium)
          .lineLimit(1)
      } else {
        Text("No note open")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 4)
    .selectionDisabled()
    .help(notes.first?.getPreferedTitle() ?? "Open a note from the dashboard or search")
  }
}

#Preview {
  MainViewSidebar()
}
