//
//  ContentView.swift
//  Fluster Desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterData
import FlusterSwift
import SwiftData
import SwiftUI

struct ContentView: View {
  @AppStorage(AppStorageKeys.colorScheme.rawValue) private var selectedTheme: AppTheme =
    .dark
  @ObservedObject private var appState: AppState = AppState.shared
  @Environment(\.modelContext) private var modelContext
  @Environment(\.colorScheme) private var colorScheme
  @State private var columnVisibility: NavigationSplitViewVisibility = NavigationSplitViewVisibility
    .doubleColumn
 
  var body: some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      MainViewSidebar()
    } detail: {
      VStack(spacing: 0) {
        if appState.tabs.count > 1 {
          MainTabStrip()
          Divider()
        }
        NavigationStack(path: $appState.commandPaletteNavigation) {
          MainViewSwitch()
            .navigationDestination(
              for: CommandPaletteSecondaryView.self,
            ) { val in
              switch val {
                case .searchBySubject(let subject):
                  SearchBySubjectView(item: subject)
                case .searchByTag(let tag):
                  SearchByTagView(item: tag)
                case .searchByTopic(let topic):
                  SearchByTopicView(item: topic)
                case .searchByCitation(let citation):
                  SearchByCitationView(citation: citation)
                case .associateByEntriesWithEditingNote:
                  AssociateNoteWithBibEntryView(editingNoteId: appState.editingNoteId)
                case .createBibEntry(let associate):
                  BibtexEditorWebview(
                    editingNoteId: appState.editingNoteId, editingBibEntry: nil,
                    associateWithEditingNote: associate)
              case .editBibEntry(let entry):
                  BibtexEditorWebview(editingNoteId: appState.editingNoteId, editingBibEntry: entry, associateWithEditingNote: false)
              }
            }
        }
      }
    }
    .preferredColorScheme(selectedTheme.colorScheme)
    .environmentObject(appState)
    .indexesNotesInSpotlight(appState: appState)
    .assistantInspector(appState: appState)
    // PDFs opened from pages without a preview (note details) show in a sheet.
    .pdfViewerFallback()
    .audioBar()
    .task {
      // Settings › Conundrum Server › "Start with Fluster".
      if UserDefaults.standard.bool(forKey: ConundrumServerController.autoStartKey) {
        await ConundrumServerController.shared.start()
      }
      await PlainTextRefresh.runIfNeeded(
        modelContext: modelContext, uiParams: UIParamsProvider().toParams(colorScheme: colorScheme))
    }
    .onReceive(MainNavigationEventEmitter.shared.viewUpdatePublisher) { newValue in
      appState.mainView = newValue
    }
  }
}
