//
//  main_dashboard_view.swift
//  fluster_desktop
//
//  Created by Andrew on 1/14/26.
//

import FlusterAI
import FlusterData
import SwiftData
import SwiftUI

/// The dashboard. Every row sits on one grid (see `DashboardLayout`): the same gap everywhere,
/// full-width rows, rows split two thirds / one third, and rows of equal tiles or cards. Cards in
/// a row share its height. Below `DashboardLayout.wideBreakpoint` the rows stack into one column.
struct ModularDashboardView: View {
  /// Only the note read most recently, for the "pick up where you left off" card.
  private static var lastReadDescriptor: FetchDescriptor<NoteModel> {
    var descriptor = FetchDescriptor<NoteModel>(
      sortBy: [SortDescriptor(\.lastRead, order: .reverse)])
    descriptor.fetchLimit = 1
    return descriptor
  }
  @Query(ModularDashboardView.lastReadDescriptor) private var lastRead: [NoteModel]
  /// The "Dashboard insight" AI setting.
  @AppStorage(AIFeature.dashboardInsight.storageKey) private var insightMode: String =
    AIOptionalMode.localOnly.rawValue

  var body: some View {
    GeometryReader { geo in
      let contentWidth = min(
        geo.size.width - DashboardLayout.pagePadding * 2, DashboardLayout.maxContentWidth)
      let metrics = DashboardMetrics(width: max(contentWidth, 0))
      ScrollView {
        VStack(alignment: .leading, spacing: DashboardLayout.gutter) {
          DashboardHeaderView()
            .padding(.bottom, 4)
          QuickActionDashboardSectionView(metrics: metrics)
          if let note = lastRead.first {
            // Reading the setting here makes the row re-evaluate when it changes.
            if insightMode != AIOptionalMode.disabled.rawValue, DashboardInsightView.isAvailable {
              DashboardSplitRow(
                metrics: metrics,
                leading: { ContinueNoteCardView(note: note) },
                trailing: { DashboardInsightView() }
              )
            } else {
              ContinueNoteCardView(note: note)
            }
          }
          DashboardStatTilesView(metrics: metrics)
          DashboardSplitRow(
            metrics: metrics,
            leading: { WeeklyActivityChartView() },
            trailing: { SubjectBreakdownChartView() }
          )
          listRow(metrics: metrics)
        }
        .frame(width: metrics.width, alignment: .leading)
        .padding(.vertical, DashboardLayout.pagePadding)
        .frame(maxWidth: .infinity)
      }
      .scrollIndicators(.never)
    }
  }

  /// Recent notes, bookmarks and topics: three equal cards, or stacked on narrow windows.
  @ViewBuilder
  private func listRow(metrics: DashboardMetrics) -> some View {
    if metrics.isWide {
      HStack(alignment: .top, spacing: DashboardLayout.gutter) {
        RecentNotesDashboardSectionView()
          .frame(width: metrics.span(1, of: 3))
        BookmarksDashboardSectionView()
          .frame(width: metrics.span(1, of: 3))
        TopicsDashboardSectionView()
          .frame(width: metrics.span(1, of: 3))
      }
      .fixedSize(horizontal: false, vertical: true)
    } else {
      RecentNotesDashboardSectionView()
      BookmarksDashboardSectionView()
      TopicsDashboardSectionView()
    }
  }
}

#Preview {
  ModularDashboardView()
}
