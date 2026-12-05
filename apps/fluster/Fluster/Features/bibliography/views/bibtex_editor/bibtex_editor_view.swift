//
//  bibtex_editor_view.swift
//  Fluster
//
//  Created by Andrew on 3/13/26.
//

import FlusterBibliography
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit

public struct BibtexEditorWebview: View {
  @Binding public var editingItem: BibEntryModel?
  @Binding public var editingNote: NoteModel?
  @State private var showWebView: Bool = false
  public var associateWithEditingNote: Bool = true
  @Binding private var webView: WKWebView
  @Binding private var newItemData: String
  @Binding private var errorMessage: EditorErrorMessage?
  /// Shown after saving when the edit changed the citation key, which was put back.
  @State private var keptKeyNotice: String?
  @Environment(\.modelContext) private var modelContext: ModelContext
  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @Environment(\.dismiss) private var dismiss

  init(
    editingItem: Binding<BibEntryModel?>,
    editingNote: Binding<NoteModel?>,
    associateWithEditingNote: Bool = true,
    webView: Binding<WKWebView>,
    errorMessage: Binding<EditorErrorMessage?>,
    newItemContent: Binding<String>
  ) {
    self._newItemData = newItemContent
    self._errorMessage = errorMessage
    self._editingItem = editingItem
    self._editingNote = editingNote
    self._webView = webView
    self.associateWithEditingNote = associateWithEditingNote
  }

  public var body: some View {
    let errorModalOpen = Binding(
      get: {
        return errorMessage != nil
      },
      set: { newValue in
        if newValue == false {
          errorMessage = nil
        }
      })
    IosWebviewContainer(
      implementation: .bibEditor,
      editingNote: $editingNote,
      webView: $webView,
      show: $showWebView,
      url: URL.embeddedFlusterUrl(
        folder: "bibtex_editor_webview_ipad",
        fileName: "index_ipad.html"),
      messageHandlerKeys: [
        SplitviewEditorWebviewActions.onBibEditorChange.rawValue
      ],
      messageHandler: self.messageHandler,
      // An existing entry's BibTeX (`newItemData`, set by the presenting view) goes in the editor.
      // Captures values, not the view, so the closure can be `@Sendable`.
      onLoad: { [content = editingItem == nil ? "" : newItemData, webView] in
        await Self.showStagedContent(content, in: webView)
      },
      srcUrl: "/bibtex_editor_webview_ipad"
    )
    .alert(
      "Editor Error", isPresented: errorModalOpen,
      actions: {
        Button(
          action: {
            errorMessage = nil
          },
          label: {
            Label(
              title: {
                Text(
                  ["Got it", "Understood", "Confirm", "OK", "Continue"].randomElement() ?? "Got it")
              },
              icon: {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
              })
          })
      },
      message: {
        Text(errorMessage?.title ?? "Unknown Error")
      }
    )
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
  }

  func handleSave() {
    if newItemData.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      errorMessage = EditorErrorMessage(
        id: .attemptToSaveEmptyBibEntry, title: "Can't save an empty bibliography entry.",
        desc: nil)
      return
    }
    if let editingItem = self.editingItem {
      // Same entry, same id and citation key: notes that cite it keep working.
      do {
        let outcome = try editingItem.applyEdit(newItemData, in: modelContext)
        try? modelContext.save()
        if let message = outcome.keptKeyMessage {
          keptKeyNotice = message
        } else {
          dismiss()
        }
      } catch {
        errorMessage = EditorErrorMessage(
          id: .invalidBibEntryEdit, title: error.localizedDescription, desc: nil)
      }
    } else {
      let splitByEntry = FlusterBibliography.splitBiblatexToRawStrings(fileContent: newItemData)
      for entryText in splitByEntry {
        // Updates the existing entry when the citation key is already in the bibliography.
        guard let item = try? BibEntryModel.upsert(data: entryText, in: modelContext) else { continue }
        if let en = editingNote, associateWithEditingNote {
          en.addCitation(citation: item, strategy: .userAdded)
        }
      }

      Task(priority: .high) {
        do {
          try await EditorState.setEditorBibContent(content: "", eval: webView.evaluateJavaScript)
        } catch {
          print("Error: \(error.localizedDescription)")
        }
      }
      dismiss()
    }
  }

  /// Puts the staged BibTeX in the editor when editing an existing entry.
  static func showStagedContent(_ content: String, in webView: WKWebView) async {
    guard !content.isEmpty else { return }
    do {
      try await EditorState.setEditorBibContent(content: content, eval: webView.evaluateJavaScript)
    } catch {
      print("Error: \(error.localizedDescription)")
    }
  }

  func handleBibEditorChange(_ bibContent: String) {
    newItemData = bibContent
  }

  func messageHandler(_ messageKey: String, _ messageBody: Any) {
    print("Message Received: \(messageKey)")
    switch messageKey {
      case SplitviewEditorWebviewActions.onBibEditorChange.rawValue:
        self.handleBibEditorChange(messageBody as! String)
      default:
        return
    }
  }
}
