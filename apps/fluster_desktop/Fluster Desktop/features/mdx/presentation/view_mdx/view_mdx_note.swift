//
//  view_mdx_note.swift
//  Fluster
//
//  Created by Andrew on 1/19/26.
//

import ConundrumSwift
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit

struct MdxContentWebview: View {
  var editingNoteId: String?
  /// False when embedded next to an editor that has its own toolbar.
  var showsToolbar: Bool = true
  /// True when shown next to ConundrumEditor: every new parse of the note is shown immediately.
  var followsEditor: Bool = false
  @State private var mdxWebview: WKWebView = WKWebView(
    frame: .zero, configuration: getWebViewConfig()
  )

  @Environment(\.modelContext) private var modelContext
  @Query private var notes: [NoteModel]
  @AppStorage(AppStorageKeys.embeddedCslFile.rawValue) private var cslFormat: EmbeddedCslFileSwift =
    .apa

  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) var codeBlockThemeDark:
    SupportedCodeBlockTheme = .dracula
  @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) var codeBlockThemeLight:
    SupportedCodeBlockTheme = .monokaiExtendedLight
  @AppStorage(AppStorageKeys.webviewFontScale.rawValue) var webviewFontScale: Double = 1
  @AppStorage(AppStorageKeys.webviewMathFontScale.rawValue) var webviewMathFontScale: Double = 1.2

  var editingNote: NoteModel? {
    notes.isEmpty ? nil : notes.first!
  }

  init(editingNoteId: String?, showsToolbar: Bool = true, followsEditor: Bool = false) {
    self.editingNoteId = editingNoteId
    self.showsToolbar = showsToolbar
    self.followsEditor = followsEditor
    if let _id = editingNoteId {
      let predicate = #Predicate<NoteModel> { $0.id == _id }
      _notes = Query(filter: predicate)
    } else {
      _notes = Query(
        filter: #Predicate<NoteModel> { note in
          false
        })
    }
  }

  var body: some View {
    if editingNoteId == nil {
      NoNoteSelectedView()
    } else {
      WebViewContainerView(
        implementation: WebviewImplementation.mdxViewer,
        editingNoteId: editingNoteId,
        webview: $mdxWebview,
        url: URL.embeddedFlusterUrl(
          folder: "standalone_mdx_preview_mac", fileName: "index_mac.html"),
        messageHandlerKeys: [
          MdxPreviewWebviewActions.onTagClick.rawValue,
          SplitviewEditorWebviewActions.setWebviewLoaded.rawValue,
          SplitviewEditorWebviewActions.requestSplitviewEditorData.rawValue,
          MdxPreviewWebviewActions.requestNoteData.rawValue
        ],
        messageHandler: messageHandler,
        onLoad: onWebviewLoad,
        mathjaxFontUrl: "/standalone_mdx_preview_mac",
        followsExternalEditor: followsEditor
      )
      // Beside an editor, the editor's page hosts the PDF viewer.
      .pdfViewerHost(isEnabled: showsToolbar)
      // Beside an editor, the editor's page has the panel.
      .renderingDiagnosticsPanel(
        noteId: editingNoteId, noteBody: editingNote?.markdown.body, isEnabled: showsToolbar)
      .toolbar {
        if showsToolbar {
          ToolbarItem(
            placement: .primaryAction,
            content: {
              Button(
                action: {
                  if let en = editingNote {
                    en.bookmarked = !en.bookmarked
                  }
                },
                label: {
                  Label(
                    title: {
                      Text("Bookmark")
                    },
                    icon: {
                      if let en = editingNote, en.bookmarked {
                        Image(systemName: "bookmark.fill")
                          .foregroundStyle(.primary)
                      } else {
                        Image(systemName: "bookmark")
                      }
                    })
                }
              )
            })
        }
      }
      .onAppear {
        if let en = editingNote {
          en.setLastRead()
          Task {
            try? await en.preParse(
              modelContext: modelContext,
              uiParams: UiParams(
                darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
                mathFontScalar: Float(webviewMathFontScale),
                syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base))
          }
        }
      }
    }
  }

  func parseNote() async {
    if let en = editingNote {
      do {
        try await en.preParse(
          modelContext: modelContext,
          uiParams: UiParams(
            darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
            mathFontScalar: Float(webviewMathFontScale),
            syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base)
        )
      } catch {
        print("Error: \(error.localizedDescription)")
      }
    }
  }
  func onWebviewLoad() async {
  }
  public func messageHandler(_ handlerKey: String, _ messageBody: Any) {
    switch handlerKey {
      case MdxPreviewWebviewActions.requestNoteData.rawValue:
        Task(priority: .high) {
          await self.onWebviewLoad()
        }
      default:
        return
    }
  }
}
