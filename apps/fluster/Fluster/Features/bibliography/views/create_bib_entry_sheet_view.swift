//
//  create_bib_entry_sheet_view.swift
//  Fluster
//
//  Created by Andrew on 11/3/25.
//

import FlusterBibliography
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit

struct CreateBibEntrySheetView: View {
  @State private var newEntryValue: String = ""

  @State private var webView: WKWebView = WKWebView(
    frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: getConfig()
  )
  @Environment(\.modelContext) var modelContext
  @Environment(\.dismiss) var dismiss
  @Environment(ThemeManager.self) private var themeManager: ThemeManager
  @Binding private var editingNote: NoteModel?
  @Binding var editingBibEntry: BibEntryModel?
  @Binding var errorMessage: EditorErrorMessage?
  /// Shown after updating when the edit changed the citation key, which was put back.
  @State private var keptKeyNotice: String?

  let ignoreEditingNote: Bool

  init(
    ignoreEditingNote: Bool,
    editingNote: Binding<NoteModel?>,
    editingBibEntry: Binding<BibEntryModel?>,
    errorMessage: Binding<EditorErrorMessage?>
  ) {
    self._errorMessage = errorMessage
    self.ignoreEditingNote = ignoreEditingNote
    self._editingNote = editingNote
    self._editingBibEntry = editingBibEntry
    // Editing: start from the entry's BibTeX, which the editor shows once it loads.
    self._newEntryValue = State(initialValue: editingBibEntry.wrappedValue?.data ?? "")
  }

  var body: some View {
    VStack {
      Spacer(minLength: 8)
      HStack(alignment: .center) {
        if let key = editingBibEntry?.citationKey {
          Text("Editing \(key). The citation key can't change: notes cite the entry by it.")
            .font(.caption)
        } else {
          Text("Enter valid bibtex entry.")
            .font(.caption)
        }
      }
      BibtexEditorWebview(
        editingItem: $editingBibEntry,
        editingNote: $editingNote,
        associateWithEditingNote: !ignoreEditingNote,
        webView: $webView,
        errorMessage: $errorMessage,
        newItemContent: $newEntryValue
      )
      Spacer(minLength: 8)
      HStack(alignment: .center) {
        Spacer()
        Button("Cancel") {
          newEntryValue = ""
          dismiss()
        }
        Spacer()
        Button(editingBibEntry == nil ? "Create" : "Update") {
          if newEntryValue.trimmingCharacters(
            in: .whitespacesAndNewlines
          ).isEmpty {
            errorMessage = EditorErrorMessage(
              id: .attemptToSaveEmptyBibEntry,
              title: "Attempted to save an empty Biblatex string. Cannot continue.", desc: nil)
            return
          }
          if let editingBibEntry = self.editingBibEntry {
            // -- If the model needs to be updated: same entry, same id and citation key. --
            do {
              let outcome = try editingBibEntry.applyEdit(newEntryValue, in: modelContext)
              try? modelContext.save()
              if let message = outcome.keptKeyMessage {
                keptKeyNotice = message
              } else {
                finishEditing()
              }
            } catch {
              errorMessage = EditorErrorMessage(
                id: .invalidBibEntryEdit, title: error.localizedDescription, desc: nil)
            }
          } else {
            let splitContent = splitBiblatexToRawStrings(fileContent: newEntryValue)
            for bibEntryText in splitContent {
              // -- If the model should be created new. --
              // Updates the existing entry when the citation key is already in the bibliography.
              guard let newEntry = try? BibEntryModel.upsert(data: bibEntryText, in: modelContext)
              else { continue }
              if let _editingNote = editingNote, !ignoreEditingNote {
                _editingNote.addCitation(citation: newEntry, strategy: .userAdded)
              }
            }
            newEntryValue = ""
            setEditorContent(content: "")
            dismiss()
          }
        }
        .buttonStyle(.glassProminent)
        Spacer()
      }
      .padding()
      Spacer(minLength: 8)
    }
    .alert(
      "Citation Key Kept",
      isPresented: Binding(get: { keptKeyNotice != nil }, set: { if !$0 { keptKeyNotice = nil } })
    ) {
      Button("OK") {
        keptKeyNotice = nil
        finishEditing()
      }
    } message: {
      Text(keptKeyNotice ?? "")
    }
  }

  private func finishEditing() {
    setEditorContent(content: "")
    newEntryValue = ""
    dismiss()
  }
  func setEditorContent(content: String) {
    Task {
      do {
        try await EditorState.setEditorBibContent(
          content: content, eval: webView.evaluateJavaScript)
      } catch {
        print("Error: \(error.localizedDescription)")
      }
    }
  }
}
