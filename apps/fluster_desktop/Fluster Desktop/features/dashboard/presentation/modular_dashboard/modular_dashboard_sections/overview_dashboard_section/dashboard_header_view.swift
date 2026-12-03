//
//  dashboard_header_view.swift
//  Fluster
//

import FlusterData
import SwiftUI

/// Today's date and a greeting. Actions live in the quick actions row right below.
struct DashboardHeaderView: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
        .font(.caption)
        .fontWeight(.semibold)
        .foregroundStyle(.secondary)
      Text(DashboardStatistics.greeting())
        .font(.largeTitle)
        .fontWeight(.bold)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview {
  DashboardHeaderView()
}
