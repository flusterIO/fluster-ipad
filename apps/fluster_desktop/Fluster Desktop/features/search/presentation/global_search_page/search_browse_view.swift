//
//  search_browse_view.swift
//  Fluster
//

import FlusterData
import SwiftData
import SwiftUI

/// Shown on the search page before anything is typed: every subject, topic and tag, largest
/// first, each one click from its notes.
struct SearchBrowseView: View {
  @Binding var searchBySubject: SubjectModel?
  @Binding var searchByTopic: TopicModel?
  @Binding var searchByTag: TagModel?
  @Query private var subjects: [SubjectModel]
  @Query private var topics: [TopicModel]
  @Query private var tags: [TagModel]
  @State private var showAll: Bool = false

  /// How many of each kind show until "Show all" is clicked.
  private let collapsedLimit = 16

  var body: some View {
    if !subjects.isEmpty || !topics.isEmpty || !tags.isEmpty {
      DashboardCard(
        icon: "square.grid.2x2",
        title: "Browse",
        subtitle: "Jump straight to a subject, topic or tag",
        accessory: {
          if hasMore {
            Button(showAll ? "Show less" : "Show all") {
              withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
            }
            .buttonStyle(.link)
            .font(.callout)
          }
        }
      ) {
        VStack(alignment: .leading, spacing: 16) {
          if !subjects.isEmpty {
            group(title: "Subjects") {
              ForEach(limited(sorted(subjects, count: { $0.notes.count }))) { subject in
                BrowseChip(
                  label: subject.value, count: subject.notes.count,
                  color: AutoTaggableType.subject.taggableColor()
                ) { searchBySubject = subject }
              }
            }
          }
          if !topics.isEmpty {
            group(title: "Topics") {
              ForEach(limited(sorted(topics, count: { $0.notes.count }))) { topic in
                BrowseChip(
                  label: topic.value, count: topic.notes.count,
                  color: AutoTaggableType.topic.taggableColor()
                ) { searchByTopic = topic }
              }
            }
          }
          if !tags.isEmpty {
            group(title: "Tags") {
              ForEach(limited(sorted(tags, count: { $0.notes.count }))) { tag in
                BrowseChip(
                  label: tag.value, count: tag.notes.count,
                  color: AutoTaggableType.tag.taggableColor()
                ) { searchByTag = tag }
              }
            }
          }
        }
      }
    }
  }

  private var hasMore: Bool {
    subjects.count > collapsedLimit || topics.count > collapsedLimit || tags.count > collapsedLimit
  }

  /// Most notes first; ties keep their query order.
  private func sorted<Item>(_ items: [Item], count: (Item) -> Int) -> [Item] {
    let counted: [(item: Item, count: Int)] = items.map { (item: $0, count: count($0)) }
    let ordered = counted.enumerated().sorted { lhs, rhs in
      if lhs.element.count != rhs.element.count {
        return lhs.element.count > rhs.element.count
      }
      return lhs.offset < rhs.offset
    }
    return ordered.map { $0.element.item }
  }

  private func limited<Item>(_ items: [Item]) -> [Item] {
    showAll ? items : Array(items.prefix(collapsedLimit))
  }

  private func group<Content: View>(title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.subheadline)
        .fontWeight(.semibold)
        .foregroundStyle(.secondary)
      FlowLayout(spacing: 8, lineSpacing: 8) {
        content()
      }
    }
  }
}

/// A subject, topic or tag: a colored dot, its name and how many notes it has.
private struct BrowseChip: View {
  let label: String
  let count: Int
  let color: Color
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Circle()
          .fill(color)
          .frame(width: 7, height: 7)
        Text(label)
          .lineLimit(1)
        Text(count, format: .number)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      .font(.callout)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(Capsule().fill(Color.primary.opacity(hovering ? 0.12 : 0.06)))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(.easeOut(duration: 0.12), value: hovering)
    .accessibilityLabel("\(label), \(count) notes")
  }
}
