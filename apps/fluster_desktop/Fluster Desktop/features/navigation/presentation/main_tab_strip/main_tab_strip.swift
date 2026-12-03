//
//  main_tab_strip.swift
//  Fluster
//
//  A Safari-like tab strip above the page. Each tab is a page and the note it acts on (see
//  `AppTab`); only the active tab's page is alive, so background tabs cost nothing. Shown once
//  there's more than one tab.
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

struct MainTabStrip: View {
  @EnvironmentObject private var appState: AppState

  var body: some View {
    HStack(spacing: 4) {
      ForEach(appState.tabs) { tab in
        MainTabItem(tab: tab, isActive: tab.id == appState.activeTabId)
          .draggable(tab.id.uuidString)
          .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            withAnimation(.easeOut(duration: 0.15)) { appState.moveTab(id, to: tab.id) }
            return true
          }
      }
      Button {
        appState.newTab()
      } label: {
        Image(systemName: "plus")
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .help("New tab (⌘T)")
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
  }
}

private struct MainTabItem: View {
  let tab: AppTab
  let isActive: Bool
  @EnvironmentObject private var appState: AppState
  @Query private var notes: [NoteModel]
  @State private var hovering = false

  init(tab: AppTab, isActive: Bool) {
    self.tab = tab
    self.isActive = isActive
    if let id = tab.editingNoteId, tab.mainView.isNotePage {
      _notes = Query(filter: #Predicate<NoteModel> { $0.id == id })
    } else {
      _notes = Query(filter: #Predicate<NoteModel> { _ in false })
    }
  }

  private var page: (label: String, icon: String) { tab.mainView.tabLabel }

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: page.icon)
        .font(.caption)
        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
      Group {
        if let note = notes.first {
          MarkdownTextView(note.getPreferedTitle(), .inlineOnly)
        } else {
          Text(page.label)
        }
      }
      .font(.callout)
      .lineLimit(1)
      .frame(maxWidth: .infinity)
      Button {
        appState.closeTab(tab.id)
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 9, weight: .bold))
          .frame(width: 16, height: 16)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .opacity(hovering ? 1 : 0)
      .help("Close tab (⌘W)")
    }
    .padding(.horizontal, 8)
    .frame(maxWidth: .infinity, minHeight: 26)
    .background(
      RoundedRectangle(cornerRadius: 7)
        .fill(Color.primary.opacity(isActive ? 0.12 : hovering ? 0.06 : 0))
    )
    .contentShape(RoundedRectangle(cornerRadius: 7))
    .onHover { hovering = $0 }
    .onTapGesture { appState.selectTab(tab.id) }
    .help(notes.first?.getPreferedTitle() ?? page.label)
    .contextMenu {
      Button("New Tab") { appState.newTab() }
      Divider()
      Button("Close Tab") { appState.closeTab(tab.id) }
        .disabled(appState.tabs.count < 2)
      Button("Close Other Tabs") { appState.closeOtherTabs(tab.id) }
        .disabled(appState.tabs.count < 2)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
  }
}

extension View {
  /// Adds "Open in New Tab" to a view that opens a note, in the user's default note view.
  func opensNoteInNewTab(_ noteId: String) -> some View {
    modifier(OpenNoteInNewTabMenu(noteId: noteId))
  }
}

private struct OpenNoteInNewTabMenu: ViewModifier {
  let noteId: String
  @EnvironmentObject private var appState: AppState
  @AppStorage(AppStorageKeys.defaultNoteView.rawValue) private var defaultNoteView:
    DefaultNoteView = .markdown

  func body(content: Content) -> some View {
    content.contextMenu {
      Button("Open in New Tab") {
        appState.openInNewTab(noteId: noteId, view: defaultNoteView.toMainKey())
      }
    }
  }
}

extension MainViewKey {
  /// Pages that act on the tab's note, so the tab is named after the note.
  var isNotePage: Bool {
    switch self {
      case .noteEditingPage, .noteViewMdx, .paper, .editingNoteBibliography, .editingNoteDetails:
        return true
      default:
        return false
    }
  }

  /// The page's name and SF Symbol, matching the sidebar.
  var tabLabel: (label: String, icon: String) {
    let items = mainSidebarItems + globalSearchSidebarItems + noteSideBarItems
    if let item = items.first(where: { $0.id == self }) {
      return (item.label, item.icon.toSfIcon())
    }
    // Pages not in the sidebar.
    switch self {
      case .globalDictionary:
        return ("Dictionary", FlusterCategoryIcon.dictionary.toSfIcon())
      default:
        return ("Fluster", "square.on.square")
    }
  }
}
