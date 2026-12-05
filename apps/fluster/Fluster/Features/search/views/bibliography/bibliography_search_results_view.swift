//
//  bibliography_search_results_view.swift
//  Fluster
//
//  Created by Andrew on 11/5/25.
//

import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI

struct BibliographySearchResultsViewQueryWrapped: View {
  @Query() var bibEntries: [BibEntryModel]
  @Environment(\.modelContext) var modelContext
  /// The entry being deleted. Only deleted if no note uses it.
  @State private var deletingBibEntry: BibEntryModel? = nil
  /// The entry being edited. Edits keep its id and citation key.
  @State private var editingBibEntry: BibEntryModel? = nil
    @State private var errorMessage: EditorErrorMessage?
  @Binding var searchQuery: String
  @Binding var editingNote: NoteModel?

  init(searchQuery: Binding<String>, editingNote: Binding<NoteModel?>) {
    _searchQuery = searchQuery
    _editingNote = editingNote

    if !searchQuery.wrappedValue.isEmpty {
      let query_cantUseGetterInPredicate = searchQuery.wrappedValue
      _bibEntries = Query(
        filter: #Predicate<BibEntryModel> { entry in
          entry._data.localizedStandardContains(
            query_cantUseGetterInPredicate
          )
        },
        sort: [SortDescriptor(\BibEntryModel.utime, order: .reverse)],
        animation: .default
      )
    }
  }

  var filteredEntries: [BibEntryModel] {
    if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return bibEntries
    }
    let searchQueryLowercased = searchQuery.lowercased()
    return bibEntries.filter({
      $0.data.lowercased().contains(searchQueryLowercased)
    })
  }

  var body: some View {
    if bibEntries.isEmpty {
      EmptyBibSearchResultsView(
        errorMessage: $errorMessage
      )
    } else {
      List {
        ForEach(filteredEntries, id: \.id) { item in
          NavigationLink(
            destination: {
              ByBibEntrySearchResults(
                bibEntryId: item.id,
                editingNote: $editingNote
              )
            },
            label: {
              BibEntrySearchResultItemView(
                item: item,
              )
            }
          )
          .swipeActions(edge: .trailing) {
            BibEntryDeleteButton { deletingBibEntry = item }
            BibEntryEditButton { editingBibEntry = item }
              .tint(.accentColor)
          }
          .contextMenu {
            BibEntryEditButton { editingBibEntry = item }
            Divider()
            BibEntryDeleteButton { deletingBibEntry = item }
          }
        }
      }
      .bibEntryDeletion(target: $deletingBibEntry)
      .sheet(item: $editingBibEntry) { _ in
        NavigationStack {
          CreateBibEntrySheetView(
            ignoreEditingNote: true, editingNote: $editingNote, editingBibEntry: $editingBibEntry,
            errorMessage: $errorMessage
          )
          .navigationTitle("Edit Bibliography Entry")
        }
      }
      .searchable(
        text: $searchQuery,
        placement: .toolbarPrincipal,
        prompt: "Search"
      )
    }
  }
}

struct BibliographySearchResultsView: View {
  @State private var searchQuery: String = ""
  @Binding var editingNote: NoteModel?
  // TODO: Implement a modal for this error message like there is for the other.
  @State private var errorMessage: EditorErrorMessage?
  init(editingNote: Binding<NoteModel?>) {
    self._editingNote = editingNote
  }

  var body: some View {
    BibliographySearchResultsViewQueryWrapped(
      searchQuery: $searchQuery,
      editingNote: $editingNote
    )
    .toolbar(content: {
      NavigationLink(
        destination: CreateBibEntrySheetView(
          ignoreEditingNote: true, editingNote: $editingNote, editingBibEntry: .constant(nil),
          errorMessage: $errorMessage
        ),
        label: {
          Label("Create", systemImage: "plus")
        }
      )
    })
  }
}

#Preview {
  BibliographySearchResultsView(
    editingNote: .constant(nil)
  )
}
