//
//  quick_action_dashboard_section_view.swift
//  Fluster
//
//  Created by Andrew on 1/18/26.
//

import SwiftUI

/// The quick actions as one row of equal tiles (two rows of three on narrow windows).
struct QuickActionDashboardSectionView: View {
  let metrics: DashboardMetrics

  var body: some View {
    DashboardTileGrid(
      count: quickActions.count, columns: metrics.isWide ? quickActions.count : 3,
      width: metrics.width
    ) { index in
      QuickActionItemView(item: quickActions[index])
    }
  }
}
