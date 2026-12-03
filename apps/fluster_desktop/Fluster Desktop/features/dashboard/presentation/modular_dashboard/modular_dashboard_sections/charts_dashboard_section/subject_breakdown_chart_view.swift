//
//  subject_breakdown_chart_view.swift
//  Fluster
//

import Charts
import FlusterData
import SwiftData
import SwiftUI

/// How the user's notes divide up by subject. Each legend row opens that subject's notes.
struct SubjectBreakdownChartView: View {
  @Query private var subjects: [SubjectModel]
  @Query private var notes: [NoteModel]

  var body: some View {
    let shares = DashboardStatistics.subjectShares(subjects: subjects)
    let subjectsByName = Dictionary(
      subjects.map { ($0.value, $0) }, uniquingKeysWith: { first, _ in first })
    DashboardCard(icon: "chart.pie", title: "Subjects", subtitle: "Where your notes are focused") {
      if shares.isEmpty {
        DashboardEmptyState(
          icon: "chart.pie",
          message: "Give a note a subject in its front matter to see it here."
        )
      } else {
        HStack(alignment: .center, spacing: 20) {
          ZStack {
            Chart(shares) { share in
              SectorMark(
                angle: .value("Notes", share.count),
                innerRadius: .ratio(0.64),
                angularInset: 1.5
              )
              .cornerRadius(3)
              .foregroundStyle(share.color)
            }
            .chartLegend(.hidden)
            VStack(spacing: 0) {
              Text(notes.count, format: .number)
                .font(.title2)
                .fontWeight(.bold)
                .fontDesign(.rounded)
              Text(notes.count == 1 ? "note" : "notes")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
          .frame(width: 136, height: 136)
          VStack(alignment: .leading, spacing: 2) {
            ForEach(shares) { share in
              if let subject = subjectsByName[share.name] {
                NavigationLink(
                  destination: {
                    SearchBySubjectView(item: subject)
                      .navigationTitle("Notes found by subject")
                  },
                  label: { SubjectShareRow(share: share) }
                )
                .buttonStyle(.plain)
              } else {
                SubjectShareRow(share: share)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
      }
    }
  }
}

private struct SubjectShareRow: View {
  let share: DashboardSubjectShare

  var body: some View {
    HStack(spacing: 8) {
      Circle()
        .fill(share.color)
        .frame(width: 8, height: 8)
      Text(share.name)
        .lineLimit(1)
      Spacer(minLength: 8)
      Text(share.count, format: .number)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
    .font(.callout)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .dashboardRowHover()
  }
}
