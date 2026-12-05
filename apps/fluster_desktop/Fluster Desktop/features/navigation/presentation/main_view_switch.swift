//
//  main_view_switch.swift
//  fluster_desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI
import WebKit

struct MainViewSwitch: View {
  @EnvironmentObject private var appState: AppState

  @State public var editorWebview: WKWebView = WKWebView(
    frame: .zero, configuration: getWebViewConfig()
  )

  var body: some View {
    switch appState.mainView {
      case .dashboard:
        ModularDashboardView()
          .navigationTitle("")
      case .createNote:
        CreateNotePage()
          .navigationTitle("Create Note")
      case .paper:
        ViewPaperPageView(editingNoteId: appState.editingNoteId)
      case .noteEditingPage:
        MdxEditorWebview(editingNoteId: appState.editingNoteId, webView: $editorWebview)
          .navigationTitle("Editor")
      case .noteViewMdx:
        MdxContentWebview(editingNoteId: appState.editingNoteId)
          .navigationTitle("Markdown")
      case .globalBibliography:
        GlobalBibliographyPageView()
          .navigationTitle("Shared Bibliography")
      case .editingNoteBibliography:
        EditingNoteBibliographyPageView(editingNoteId: appState.editingNoteId)
          .navigationTitle("Note Bibliography")
      case .editingNoteDetails:
        NoteDetailWebview(editingNoteId: appState.editingNoteId)
          .navigationTitle("Note Details")
      case .globalDictionary:
        DictionaryPageView()
          .navigationTitle("Dictionary")
      case .bookmarks:
        BookmarksPageView()
          .navigationTitle("Bookmarks")
      case .assets:
        // Recordings, images and (later) 3D models, with the ids notes embed them by.
        AssetsPage()
          .navigationTitle("Assets")
      case .search:
        GlobalSearchPage()
          .navigationTitle("Search")
      case .settings:
        MainSettingsPageView()
          .navigationTitle("")
      case .chat:
        if #available(macOS 27.0, *) {
          ChatPageView()
            .navigationTitle("Chat")
        } else {
          ContentUnavailableView(
            "Chat needs macOS 27", systemImage: "bubble.left.and.text.bubble.right",
            description: Text("Update macOS to chat with your notes."))
        }
    }
  }
}

#Preview {
  MainViewSwitch()
}
