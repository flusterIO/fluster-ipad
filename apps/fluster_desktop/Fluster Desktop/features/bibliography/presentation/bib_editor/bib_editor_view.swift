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
import Combine

struct BibtexEditorWebview: View {
  let editingNoteId: String?
  /// If editingItem != nil, the editingItem will be updated. Else, a new bibEntry will be created
  public var editingItem: BibEntryModel?
  /// The BibTeX being edited. For an existing entry, it's applied on save with
  /// `BibEntryModel.applyEdit`, which keeps the entry's id and citation key.
  @State private var newItemData: String = ""
  /// Shown after saving when the edit changed the citation key, which was put back.
  @State private var keptKeyNotice: String?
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
  /// Which editor is showing: `useGhosttyEditor` and `editorKeymap` as last read from
  /// `UserDefaults`. Re-read whenever any setting changes, wherever it was changed (the settings
  /// page, another window), so switching editors never depends on this view being redrawn.
  @State private var editorMode = BibEditorMode.current()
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
    self._newItemData = State(initialValue: editingBibEntry?.data ?? "")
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
    .navigationTitle(editingItem == nil ? "New Bibliography Entry" : "Edit Bibliography Entry")
    .navigationSubtitle(editingItem?.citationKey.map { "Cited as \($0)" } ?? "")
    .alert(
      "Citation Key Kept",
      isPresented: Binding(get: { keptKeyNotice != nil }, set: { if !$0 { keptKeyNotice = nil } })
    ) {
      Button("OK") {
        keptKeyNotice = nil
        dismiss()
      }
    } message: {
      Text(keptKeyNotice ?? "")
    }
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
      if let entry = editingItem {
        ToolbarItem(id: "bib-entry-pdf", placement: .primaryAction) {
          BibEntryPdfToolbarButton(entry: entry)
        }
      }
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
                  Text("Save")
                },
                icon: {
                  Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                })
            }
          )
        })
    })
    // Any setting changed anywhere: re-read which editor shows, and push the keymap to the webview.
    .onReceive(
      NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
        .receive(on: RunLoop.main)
    ) { _ in
      syncEditorMode()
    }
    .onChange(of: editorKeymap) { syncEditorMode() }
    .onChange(of: useGhosttyEditor) { syncEditorMode() }
    .onAppear { syncEditorMode() }
    .task(priority: .high, {
        if editingItem != nil, !editorMode.ghostty {
            setEntryBodyByString(entryBody: newItemData)
        }
    })
  }
  private func syncEditorMode() {
    let mode = BibEditorMode.current()
    guard mode != editorMode else { return }
    let previous = editorMode
    editorMode = mode
    // The webview editor stays loaded across keymap changes: tell it about the new keymap.
    if !mode.ghostty && !previous.ghostty && mode.keymap != previous.keymap {
      Task {
        try? await setEditorKeymap(editorKeymap: mode.keymap)
      }
    }
  }

  /// The CodeMirror webview, or ConundrumEditor when the experimental Ghostty editor is enabled.
  @ViewBuilder
  private var editor: some View {
    if editorMode.ghostty {
      // Vim keymap → Helix. Basic and Emacs → the built-in editor.
      ConundrumEditor(
        text: $ghosttyEditorText, language: .bib, syntaxHighlighting: true,
        showLineNumbers: editorShowLineNumbers, vimMode: editorMode.keymap == .vim,
        helixThemes: HelixThemes(light: editorThemeLight, dark: editorThemeDark)
      )
        .onChange(of: ghosttyEditorText) { _, newValue in
          handleEditorChange(newValue: newValue)
        }
        .onAppear {
          // Picks up the current text if the setting was switched on while this editor was open.
          ghosttyEditorText = newItemData
        }
        // Rebuild on every keymap change (Helix ↔ built-in), as a theme change already does.
        .id(editorMode.keymap)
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

        if editorMode.ghostty {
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
    } else if let ei = editingItem {
      // Same entry, same id and citation key: notes that cite it keep working.
      do {
        let outcome = try ei.applyEdit(newItemData, in: modelContext)
        try? modelContext.save()
        if let message = outcome.keptKeyMessage {
          keptKeyNotice = message
        } else {
          dismiss()
        }
      } catch {
        warningMsg = NotificationItem.fromMessage(error.localizedDescription)
      }
    }
  }
  func setEditorKeymap(editorKeymap: CodeEditorKeymap) async throws {
    try await EditorState.setEditorKeymap(keymap: editorKeymap, eval: webView.evaluateJavaScript)
  }
  func handleEditorChange(newValue: String) {
    newItemData = newValue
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
    // The staged text: an existing entry's BibTeX, plus any edits not yet saved.
    setEntryBodyByString(entryBody: newItemData)
    Task {
      try? await setEditorKeymap(editorKeymap: editorKeymap)
    }
  }
}

/// The bibliography editor's choice of editor, as stored in `UserDefaults`.
private struct BibEditorMode: Equatable {
  let ghostty: Bool
  let keymap: CodeEditorKeymap

  static func current() -> BibEditorMode {
    let defaults = UserDefaults.standard
    return BibEditorMode(
      ghostty: defaults.bool(forKey: AppStorageKeys.useGhosttyEditor.rawValue),
      keymap: defaults.string(forKey: AppStorageKeys.editorKeymap.rawValue)
        .flatMap(CodeEditorKeymap.init(rawValue:)) ?? .base
    )
  }
}
