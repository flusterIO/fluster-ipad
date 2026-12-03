//
//  weekly_activity_chart_view.swift
//  Fluster
//

import Charts
import FlusterData
import SwiftData
import SwiftUI

/// Notes created and edited per week over the last twelve weeks.
struct WeeklyActivityChartView: View {
  @Query private var notes: [NoteModel]

  var body: some View {
    let weeks = DashboardStatistics.weeklyActivity(notes: notes)
    let createdTotal = weeks.reduce(0) { $0 + $1.created }
    DashboardCard(
      icon: "chart.bar.xaxis",
      title: "Activity",
      subtitle: "Notes created and edited, last 12 weeks",
      accessory: {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text(createdTotal, format: .number)
            .font(.title3)
            .fontWeight(.bold)
            .fontDesign(.rounded)
          Text("new")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    ) {
      Chart {
        ForEach(weeks) { week in
          BarMark(
            x: .value("Week", week.weekStart, unit: .weekOfYear),
            y: .value("Notes", week.created)
          )
          .foregroundStyle(by: .value("Kind", "Created"))
          .position(by: .value("Kind", "Created"))
          .cornerRadius(3)
          BarMark(
            x: .value("Week", week.weekStart, unit: .weekOfYear),
            y: .value("Notes", week.edited)
          )
          .foregroundStyle(by: .value("Kind", "Edited"))
          .position(by: .value("Kind", "Edited"))
          .cornerRadius(3)
        }
      }
      .chartForegroundStyleScale(["Created": Color.accentColor, "Edited": Color.teal])
      .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
      .chartXAxis {
        AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
          AxisGridLine()
          AxisValueLabel(format: .dateTime.month(.abbreviated).day())
        }
      }
      .chartYAxis {
        AxisMarks(position: .leading) { _ in
          AxisGridLine()
          AxisValueLabel()
        }
      }
      .frame(height: 220)
    }
  }
}
