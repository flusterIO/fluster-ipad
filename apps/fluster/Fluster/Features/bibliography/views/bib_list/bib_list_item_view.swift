//
//  bib_list_item_view.swift
//  Fluster
//
//  Created by Andrew on 11/3/25.
//

import FlusterSwift
import SwiftData
import SwiftUI
import SwiftyBibtex
import FlusterData

struct BibEntryListItemView: View {
  var item: BibEntryModel
  @Binding var editing: BibEntryModel?
  @State private var confirmationModalModel: Bool = false
  @Environment(\.modelContext) var modelContext
  @Environment(\.dismiss) var dismiss
  @Environment(NoteModel.self) var editingNote: NoteModel?
  /// The entry whose PDF picker is open, from the swipe action or context menu.
  @State private var pdfImportTarget: BibEntryModel?

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(item.getTitle())
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
      BibEntryPdfBadge(entry: item)
    }
      .swipeActions(edge: .trailing) {
        if let pdf = item.pdf {
          Button("Open PDF", systemImage: "doc.richtext") {
            PdfViewerState.shared.open(pdfId: pdf.id)
          }
          .tint(.accentColor)
        } else {
          Button("Attach PDF", systemImage: "paperclip") {
            pdfImportTarget = item
          }
          .tint(.indigo)
        }
      }
      .contextMenu {
        BibEntryPdfMenuItems(entry: item, attach: { pdfImportTarget = item })
      }
      .bibEntryPdfImporter(target: $pdfImportTarget)
      .swipeActions(
        edge: .leading,
        content: {
          Button(
            action: {
              confirmationModalModel = true
            },
            label: {
              Label("Delete", systemImage: "trash")
            }
          )
          Button(
            action: {
              editing = item
            },
            label: {
              Label("Edit", systemImage: "slider.horizontal.3")
            }
          )
          Button("Disassociate") {
            if let editingNoteExists = editingNote {
              editingNoteExists.citations.removeAll {
                $0.id == item.id
              }
            }
          }
        }
      )
      .confirmationDialog(
        "Delete this bibliography entry?",
        isPresented: $confirmationModalModel,
      ) {
        Button("Cancel", role: .cancel) {}
        Button("Delete") {
          modelContext.delete(item)
        }
      } message: {
        Text("Delete this bibliography entry?")
      }
  }
}
