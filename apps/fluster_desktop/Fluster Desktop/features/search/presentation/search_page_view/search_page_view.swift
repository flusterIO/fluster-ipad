//
//  search_page_view.swift
//  fluster_desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterData
import SwiftUI

/// A list of notes (a subject's, a topic's, a tag's, bookmarks…) that can be filtered by title.
struct SearchPageView: View {
  let notes: [NoteModel]
  @State private var searchText: String = ""
  @State private var searchByTopic: TopicModel? = nil
  @State private var searchBySubject: SubjectModel? = nil
  var filteredNotes: [NoteModel] {
    if searchText.isEmpty {
      return notes
    }
    return notes.filter { note in
      if note.frontMatter.title != nil
        && note.frontMatter.title!.localizedCaseInsensitiveContains(searchText)
      {
        return true
      }
      if note.markdown.title != nil
        && note.markdown.title!.localizedCaseInsensitiveContains(searchText)
      {
        return true
      }
      return false
    }
  }
  var body: some View {
    let results = filteredNotes
    ScrollView {
      VStack(alignment: .leading, spacing: DashboardLayout.gutter) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(searchText.isEmpty ? "Notes" : "Results")
            .font(.title2)
            .fontWeight(.semibold)
          Text(results.count, format: .number)
            .font(.title3)
            .foregroundStyle(.secondary)
            .monospacedDigit()
          Spacer()
        }
        if results.isEmpty {
          if searchText.isEmpty {
            ContentUnavailableView(
              "No Notes", systemImage: "text.document",
              description: Text("There are no notes here yet."))
              .padding(.top, 40)
          } else {
            ContentUnavailableView.search(text: searchText)
              .padding(.top, 40)
          }
        } else {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(results, id: \.id) { note in
              NoteSearchResultItemView(
                item: note, searchByTopic: $searchByTopic, searchBySubject: $searchBySubject,
                dismissOnNavigate: true
              )
            }
          }
        }
      }
      .padding(DashboardLayout.pagePadding)
      .frame(maxWidth: 880)
      .frame(maxWidth: .infinity)
    }
    .scrollContentBackground(.hidden)
    .scrollIndicators(.hidden)
    .navigationDestination(
      item: $searchByTopic,
      destination: { topic in
        SearchByTopicView(item: topic)
      }
    )
    .navigationDestination(
      item: $searchBySubject,
      destination: { subject in
        SearchBySubjectView(item: subject)
      }
    )
    .searchable(
      text: $searchText, placement: .toolbarPrincipal, prompt: Text("Search results"))
  }
}

#Preview {
  SearchPageView(
    notes: [NoteModel.fromNoteBody(noteBody: "# My Note")]
  )
}
