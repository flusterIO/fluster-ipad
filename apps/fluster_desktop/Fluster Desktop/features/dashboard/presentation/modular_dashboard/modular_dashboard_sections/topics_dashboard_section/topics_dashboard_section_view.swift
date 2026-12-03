//
//  topics_dashboard_section_view.swift
//  Fluster
//
//  Created by Andrew on 1/19/26.
//

import FlusterData
import SwiftData
import SwiftUI

/// The topics used most recently. Each row opens that topic's notes.
struct TopicsDashboardSectionView: View {
  private static var descriptor: FetchDescriptor<TopicModel> {
    var descriptor = FetchDescriptor<TopicModel>(
      sortBy: [SortDescriptor(\.lastAccess, order: .reverse)])
    descriptor.fetchLimit = dashboardListLimit
    return descriptor
  }
  @Query(TopicsDashboardSectionView.descriptor) private var topics: [TopicModel]
  @EnvironmentObject private var appState: AppState

  var body: some View {
    DashboardCard(
      icon: "number",
      title: "Topics",
      subtitle: "Click a topic to see its notes",
      accessory: { DashboardSeeAllButton { appState.mainView = .search } }
    ) {
      if topics.isEmpty {
        DashboardEmptyState(
          icon: "number", message: "Give a note a topic in its front matter to see it here.")
      } else {
        VStack(spacing: 2) {
          ForEach(topics) { topic in
            NavigationLink(
              destination: {
                SearchByTopicView(item: topic)
                  .navigationTitle("Notes found by topic")
              },
              label: {
                DashboardListRow(
                  icon: "number",
                  iconColor: AutoTaggableType.topic.taggableColor(),
                  subtitle: topic.notes.count == 1 ? "1 note" : "\(topic.notes.count) notes",
                  trailing: topic.lastAccess.toRelativeTimeString(unitsStyle: .short)
                ) {
                  Text(topic.value)
                }
              }
            )
            .buttonStyle(.plain)
          }
        }
      }
    }
  }
}

#Preview {
  TopicsDashboardSectionView()
}
