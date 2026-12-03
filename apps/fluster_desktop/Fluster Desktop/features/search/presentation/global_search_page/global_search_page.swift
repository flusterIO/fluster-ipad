//
//  global_search_page.swift
//  Fluster
//
//  Created by Andrew on 1/19/26.
//

import FlusterData
import SwiftData
import SwiftUI

// PERFORMANCE: This *desperately* needs to be moved to the database instead of holding everything in memory.
enum GlobalSearchFunction: String, CaseIterable {
  case fullText = "Full Text"
  case byTitle = "By Title"
  func toQuery(notes: [NoteModel], query: String) -> [NoteModel] {
    switch self {
      case .byTitle:
        notes.filter { note in
          let title = note.getPreferedTitle()
          return title != DEFAULT_NOTE_TITLE && title.localizedCaseInsensitiveContains(query)
        }
      case .fullText:
        notes.filter { note in
          if let plainText = note.markdown.plainText {
            return plainText.localizedCaseInsensitiveContains(query)
          } else {
            return note.markdown.body.localizedCaseInsensitiveContains(query)
          }
        }
    }
  }
}

/// How search results and the list of all notes are ordered.
enum GlobalSearchSort: String, CaseIterable, Identifiable {
  case lastEdited = "Last Edited"
  case lastOpened = "Last Opened"
  case created = "Date Created"
  case title = "Title"

  var id: String { rawValue }

  func sorted(_ notes: [NoteModel]) -> [NoteModel] {
    switch self {
      case .lastEdited:
        return notes.sorted { $0.utime > $1.utime }
      case .lastOpened:
        return notes.sorted { $0.lastRead > $1.lastRead }
      case .created:
        return notes.sorted { $0.ctime > $1.ctime }
      case .title:
        return notes.sorted {
          $0.getPreferedTitle().localizedStandardCompare($1.getPreferedTitle()) == .orderedAscending
        }
    }
  }
}

struct GlobalSearchPage: View {
  @Query public var notes: [NoteModel]
  @AppStorage(AppStorageKeys.globalSearchFunctionMac.rawValue) private var searchType:
    GlobalSearchFunction = .fullText
  @State private var sort: GlobalSearchSort = .lastEdited
  @State private var searchByTopic: TopicModel? = nil
  @State private var searchBySubject: SubjectModel? = nil
  @State private var searchByTag: TagModel? = nil
  @State private var query: String = ""

  private var trimmedQuery: String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var filteredNotes: [NoteModel] {
    let matches = trimmedQuery.isEmpty ? notes : searchType.toQuery(notes: notes, query: query)
    return sort.sorted(matches)
  }

  var body: some View {
    let results = filteredNotes
    ScrollView {
      VStack(alignment: .leading, spacing: DashboardLayout.gutter) {
        if trimmedQuery.isEmpty {
          SearchBrowseView(
            searchBySubject: $searchBySubject,
            searchByTopic: $searchByTopic,
            searchByTag: $searchByTag
          )
          .padding(.bottom, 8)
        }
        resultsHeader(count: results.count)
        if results.isEmpty {
          if trimmedQuery.isEmpty {
            ContentUnavailableView(
              "No Notes Yet",
              systemImage: "text.document",
              description: Text("Notes you create will show up here.")
            )
            .padding(.top, 40)
          } else {
            ContentUnavailableView.search(text: trimmedQuery)
              .padding(.top, 40)
          }
        } else {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(results, id: \.id) { note in
              NoteSearchResultItemView(
                item: note, searchByTopic: $searchByTopic, searchBySubject: $searchBySubject,
                dismissOnNavigate: true,
                highlight: searchType == .fullText && !trimmedQuery.isEmpty ? trimmedQuery : nil
              )
            }
          }
        }
      }
      .padding(DashboardLayout.pagePadding)
      .frame(maxWidth: 880)
      .frame(maxWidth: .infinity)
    }
    .scrollIndicators(.never)
    .onChange(
      of: searchType,
      {
        query = ""
      }
    )
    .searchable(text: $query, placement: .toolbarPrincipal, prompt: searchPrompt)
    .toolbar {
      ToolbarItem {
        Picker(
          selection: $searchType,
          content: {
            ForEach(GlobalSearchFunction.allCases, id: \.rawValue) { searchFunc in
              Text(searchFunc.rawValue).tag(searchFunc)
            }
          },
          label: {
            Label(
              title: {
                Text("Search Type")
              },
              icon: {
                Image(systemName: "magnifyingglass")
              })
          }
        )
        .pickerStyle(.segmented)
        .help("Search the full text of every note, or titles only")
      }
      ToolbarItem {
        Menu(
          content: {
            Picker("Sort By", selection: $sort) {
              ForEach(GlobalSearchSort.allCases) { option in
                Text(option.rawValue).tag(option)
              }
            }
            .pickerStyle(.inline)
          },
          label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
          }
        )
        .help("Sort by \(sort.rawValue.lowercased())")
      }
    }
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
    .navigationDestination(
      item: $searchByTag,
      destination: { tag in
        SearchByTagView(item: tag)
          .navigationTitle("Search By Tag")
      }
    )
  }

  private var searchPrompt: Text {
    Text(searchType == .fullText ? "Search all notes" : "Search note titles")
  }

  /// "All Notes · 42" before anything is typed; "3 results" while searching.
  @ViewBuilder
  private func resultsHeader(count: Int) -> some View {
    HStack(alignment: .firstTextBaseline) {
      if trimmedQuery.isEmpty {
        Text("All Notes")
          .font(.title2)
          .fontWeight(.semibold)
        Text(count, format: .number)
          .font(.title3)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      } else {
        Text(count == 1 ? "1 result" : "\(count) results")
          .font(.title2)
          .fontWeight(.semibold)
        Text(searchType == .fullText ? "in the full text of your notes" : "in note titles")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Text("Sorted by \(sort.rawValue.lowercased())")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }
}
