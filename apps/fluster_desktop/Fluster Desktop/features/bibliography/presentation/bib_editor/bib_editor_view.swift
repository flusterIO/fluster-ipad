//
//  create_bib_entry_view.swift
//  Fluster
//
//  Created by Andrew on 2/18/26.
//

import ConundrumEditor
import FlusterBibliography
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit

struct BibtexEditorWebview: View {
  let editingNoteId: String?
  /// If editingItem != nil, the editingItem will be updated. Else, a new bibEntry will be created
  public var editingItem: BibEntryModel?
  @State private var newItemData: String = ""
  @State private var showCantSaveEmpty: Bool = false
  @State private var webView: WKWebView = WKWebView(
    frame: .zero, configuration: getWebViewConfig()
  )
  @State private var warningMsg: NotificationItem? = nil
  @Environment(\.modelContext) private var modelContext: ModelContext
  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @Environment(\.dismiss) private var dismiss
  @AppStorage(AppStorageKeys.editorKeymap.rawValue) private var editorKeymap: CodeEditorKeymap =
    .base
  @AppStorage(AppStorageKeys.editorThemeDark.rawValue) private var editorThemeDark:
    CodeEditorTheme = .dracula
  @AppStorage(AppStorageKeys.editorThemeLight.rawValue) private var editorThemeLight:
    CodeEditorTheme = .materialLight
  /// Experimental: when true, the Ghostty-based ConundrumEditor replaces the CodeMirror webview.
  @AppStorage(AppStorageKeys.useGhosttyEditor.rawValue) private var useGhosttyEditor: Bool = false
  @AppStorage(AppStorageKeys.editorShowLineNumbers.rawValue) private var editorShowLineNumbers:
    Bool = true
  /// The text shown in ConundrumEditor. Only used when `useGhosttyEditor` is true.
  @State private var ghosttyEditorText: String
  /// If associateWithEditingNote == true, *new* BibEntryModel will be associated with the note currently being edited.
  var associateWithEditingNote: Bool = true
  @Query private var notes: [NoteModel]
  var editingNote: NoteModel? {
    notes.isEmpty ? nil : notes.first
  }

  init(
    editingNoteId: String?,
    editingBibEntry: BibEntryModel?,
    associateWithEditingNote: Bool = false
  ) {
    self.associateWithEditingNote = associateWithEditingNote
    self.editingNoteId = editingNoteId
    self.editingItem = editingBibEntry
    self._ghosttyEditorText = State(initialValue: editingBibEntry?.data ?? "")
    if let id = editingNoteId {
      self._notes = Query(
        filter: #Predicate<NoteModel> { note in
          note.id == id
        }
      )
    } else {
      self._notes = Query(
        filter: #Predicate<NoteModel> { note in
          false
        }
      )
    }
  }

  var body: some View {
    editor
    .sheet(
      item: $warningMsg,
      content: { s in
        NotificationConfirmationContainerView(
          buttonText: "Go back",
          content: {
            Text(s.msg)
          })
      }
    )
    .toolbar(content: {
      ToolbarItem(
        id: "save-bib-entry", placement: .primaryAction,
        content: {
          Button(
            action: {
              handleSave()
            },
            label: {
              Label(
                title: {
                  Text("Success")
                },
                icon: {
                  Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                })
            }
          )
        })
    })
    .onChange(
      of: editorKeymap,
      {
        guard !useGhosttyEditor else { return }
        Task {
          try? await setEditorKeymap(editorKeymap: editorKeymap)
        }
      }
    )
    .task(priority: .high, {
        if let ei = editingItem, !useGhosttyEditor {
            await self.setBibEntryData(data: ei)
        }
    })
  }
  /// The CodeMirror webview, or ConundrumEditor when the experimental Ghostty editor is enabled.
  @ViewBuilder
  private var editor: some View {
    if useGhosttyEditor {
      // Vim keymap → Helix. Basic and Emacs → the built-in editor.
      ConundrumEditor(
        text: $ghosttyEditorText, language: .bib, syntaxHighlighting: true,
        showLineNumbers: editorShowLineNumbers, vimMode: editorKeymap == .vim,
        helixThemes: HelixThemes(light: editorThemeLight, dark: editorThemeDark)
      )
        .onChange(of: ghosttyEditorText) { _, newValue in
          handleEditorChange(newValue: newValue)
        }
        .onAppear {
          // Picks up the current text if the setting was switched on while this editor was open.
          ghosttyEditorText = editingItem?.data ?? newItemData
        }
    } else {
      WebViewContainerView(
        implementation: WebviewImplementation.bibEditor,
        editingNoteId: editingNoteId,
        webview: $webView,
        url: URL.embeddedFlusterUrl(folder: "bibtex_editor_webview_mac", fileName: "index_mac.html"),
        messageHandlerKeys: [
          SplitviewEditorWebviewActions.onBibEditorChange.rawValue,
          BibtexEditorWebviewActions.requestBibtexEditorData.rawValue,
          BibtexEditorWebviewActions.setWebviewLoaded.rawValue
        ],
        messageHandler: messageHandler,
        onLoad: onWebviewLoad,
        mathjaxFontUrl: "/bibtex_editor_webview_mac"
      )
    }
  }

  func handleSave() {
    // Nothing to do if editingItem != nil, item should have been updated as the content was updated. Thanks to Apple's magic, that's all that needs to be done, which still blows my mind.
    if editingItem == nil {
      if newItemData.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          warningMsg = NotificationItem.fromMessage("You can't save an empty file. Please enter valid biblatex.")
      } else {
        let splitByEntry = FlusterBibliography.splitBiblatexToRawStrings(fileContent: newItemData)
        for entryText in splitByEntry {
          // Updates the existing entry when the citation key is already in the bibliography.
          guard let item = try? BibEntryModel.upsert(data: entryText, in: modelContext) else {
            warningMsg = NotificationItem.fromMessage("Couldn't save that bibliography entry.")
            continue
          }
          if let en = editingNote, associateWithEditingNote {
            en.addCitation(citation: item, strategy: .userAdded)
          }
        }

        if useGhosttyEditor {
          ghosttyEditorText = ""
        } else {
          Task(priority: .high) {
            do {
              try await EditorState.setEditorBibContent(content: "", eval: webView.evaluateJavaScript)
            } catch {
              print("Error: \(error.localizedDescription)")
            }
          }
        }
        dismiss()
      }
    } else {
      let splitByEntry = FlusterBibliography.splitBiblatexToRawStrings(fileContent: newItemData)
      if let ei = editingItem, splitByEntry.count == 1 {
        ei.data = splitByEntry[0]
        modelContext.insert(ei)
      } else {
      }
    }
  }
  func setEditorKeymap(editorKeymap: CodeEditorKeymap) async throws {
    try await EditorState.setEditorKeymap(keymap: editorKeymap, eval: webView.evaluateJavaScript)
  }
  func handleEditorChange(newValue: String) {
    if let ei = editingItem {
      ei.data = newValue
    } else {
      newItemData = newValue
    }
  }
  func setEntryBodyByString(entryBody: String) {
    Task {
      do {
        try await BibtexEditorClient.setBibEntryContent(
          entryBody: entryBody, evalutateJavaScript: webView.evaluateJavaScript)
      } catch {
        print("Error setting bibliography editor data: \(error.localizedDescription)")
      }
    }
  }
  func setBibEntryData(data: BibEntryModel) async {
      do {
        try await BibtexEditorClient.setBibEntryContent(
          entryBody: data.data, evalutateJavaScript: webView.evaluateJavaScript)
      } catch {
        print("Error setting bibliography editor data: \(error.localizedDescription)")
      }
  }
  func messageHandler(_ msgKey: String, msgBody: Any) {
    switch msgKey {
      case SplitviewEditorWebviewActions.onBibEditorChange.rawValue:
        handleEditorChange(newValue: msgBody as! String)
      case BibtexEditorWebviewActions.requestBibtexEditorData.rawValue:
        Task(priority: .high) {
          await onWebviewLoad()
        }
      case BibtexEditorWebviewActions.setWebviewLoaded.rawValue:
        print("Webview Loaded...")
      default:
        return
    }
  }
  func onWebviewLoad() async {
    if let entry = editingItem {
      await setBibEntryData(data: entry)
    } else {
      setEntryBodyByString(entryBody: newItemData)
    }
    Task {
      try? await setEditorKeymap(editorKeymap: editorKeymap)
    }
  }
}
