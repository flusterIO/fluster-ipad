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
  /// The entry being deleted. Only deleted if no note uses it.
  @State private var deletionTarget: BibEntryModel?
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
          BibEntryDeleteButton { deletionTarget = item }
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
      .bibEntryDeletion(target: $deletionTarget)
  }
}
