//
//  bib_list_view.swift
//  Fluster
//
//  Created by Andrew on 11/3/25.
//

import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI

struct BibListView: View {
  @Environment(ThemeManager.self) private var themeManager: ThemeManager
  @Environment(\.modelContext) var modelContext
  var items: [BibEntryModel]
  @Binding var editingBibEntry: BibEntryModel?
  @Binding var editingNote: NoteModel?
  /// The entry being deleted. Only deleted if no note uses it.
  @State private var deletionTarget: BibEntryModel?
  @State private var errorMessage: EditorErrorMessage?

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      if items.isEmpty {
        Text("No bibliography entries found.")
          .font(.title)
      } else {
        List {
          ForEach(items, id: \.id) { item in
            NavigationLink(
              destination: ByBibEntrySearchResults(
                bibEntryId: item.id,
                editingNote: $editingNote
              ),
              label: {
                BibEntrySearchResultItemView(item: item)
              }
            )
            .swipeActions(
              edge: .leading,
              allowsFullSwipe: true,
              content: {
                Button(
                  action: {
                    editingNote?.diassociateBibEntry(
                      bibEntry: item
                    )
                  },
                  label: {
                    Label(
                      "Disassociate",
                      systemImage: "x.circle.fill"
                    )
                  }
                )
              }
            )
            .swipeActions(edge: .trailing) {
              BibEntryDeleteButton { deletionTarget = item }
              BibEntryEditButton { editingBibEntry = item }
                .tint(.accentColor)
            }
            .contextMenu {
              BibEntryEditButton { editingBibEntry = item }
              Button("Remove from Note", systemImage: "x.circle") {
                editingNote?.diassociateBibEntry(bibEntry: item)
              }
              Divider()
              BibEntryDeleteButton { deletionTarget = item }
            }
          }
        }
        .bibEntryDeletion(target: $deletionTarget)
      }
    }
    // Edits keep the entry's id and citation key, so the note's citations still work.
    .sheet(item: $editingBibEntry) { _ in
      NavigationStack {
        CreateBibEntrySheetView(
          ignoreEditingNote: true, editingNote: $editingNote, editingBibEntry: $editingBibEntry,
          errorMessage: $errorMessage
        )
        .navigationTitle("Edit Bibliography Entry")
      }
    }
  }
}

#Preview {
  BibListView(
    items: [],
    editingBibEntry: .constant(nil),
    editingNote: .constant(nil),
  )
}
