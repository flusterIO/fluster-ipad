//
//  dashboard_statistics.swift
//  Fluster
//

import FlusterData
import Foundation
import SwiftUI

/// Notes created and edited in one week, for the dashboard's activity chart.
struct DashboardWeekActivity: Identifiable {
  let weekStart: Date
  let created: Int
  let edited: Int
  var id: Date { weekStart }
}

/// One slice of the dashboard's subject chart.
struct DashboardSubjectShare: Identifiable {
  let name: String
  let count: Int
  let color: Color
  var id: String { name }
}

enum DashboardStatistics {
  /// Colors for the subject chart's slices, in order. The last is used for "Other".
  static let subjectPalette: [Color] = [.blue, .purple, .orange, .teal, .pink, .gray]

  /// Notes created and last edited per week, oldest first, ending with the current week.
  static func weeklyActivity(
    notes: [NoteModel],
    weeks: Int = 12,
    now: Date = .now,
    calendar: Calendar = .current
  ) -> [DashboardWeekActivity] {
    guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else {
      return []
    }
    let starts: [Date] = (0..<weeks).reversed().compactMap {
      calendar.date(byAdding: .weekOfYear, value: -$0, to: thisWeek)
    }
    var created: [Date: Int] = [:]
    var edited: [Date: Int] = [:]
    for note in notes {
      if let week = calendar.dateInterval(of: .weekOfYear, for: note.ctime)?.start {
        created[week, default: 0] += 1
      }
      if let week = calendar.dateInterval(of: .weekOfYear, for: note.utime)?.start {
        edited[week, default: 0] += 1
      }
    }
    return starts.map {
      DashboardWeekActivity(weekStart: $0, created: created[$0] ?? 0, edited: edited[$0] ?? 0)
    }
  }

  /// Notes per subject: the largest `limit - 1` subjects, then everything else as "Other".
  static func subjectShares(subjects: [SubjectModel], limit: Int = 6) -> [DashboardSubjectShare] {
    // Spelled out step by step with explicit types: chained closures over tuples here are slow
    // for the type checker and failed to compile.
    var counted: [SubjectCount] = []
    for subject in subjects {
      let count: Int = subject.notes.count
      if count > 0 {
        counted.append(SubjectCount(name: subject.value, count: count))
      }
    }
    if counted.isEmpty {
      return []
    }
    counted.sort(by: SubjectCount.isOrderedBefore)

    let shownCount: Int = counted.count > limit ? limit - 1 : counted.count
    let otherColorIndex: Int = subjectPalette.count - 1
    var shares: [DashboardSubjectShare] = []
    for index in 0..<shownCount {
      let item: SubjectCount = counted[index]
      let color: Color = subjectPalette[min(index, otherColorIndex - 1)]
      shares.append(DashboardSubjectShare(name: item.name, count: item.count, color: color))
    }

    var rest: Int = 0
    for index in shownCount..<counted.count {
      rest += counted[index].count
    }
    if rest > 0 {
      shares.append(
        DashboardSubjectShare(name: "Other", count: rest, color: subjectPalette[otherColorIndex]))
    }
    return shares
  }

  /// A subject's name and how many notes it has.
  private struct SubjectCount {
    let name: String
    let count: Int

    /// Most notes first; ties alphabetically.
    static func isOrderedBefore(_ lhs: SubjectCount, _ rhs: SubjectCount) -> Bool {
      if lhs.count != rhs.count {
        return lhs.count > rhs.count
      }
      return lhs.name < rhs.name
    }
  }

  /// "Good morning", "Good afternoon" or "Good evening".
  static func greeting(now: Date = .now, calendar: Calendar = .current) -> String {
    switch calendar.component(.hour, from: now) {
      case 5..<12: return "Good morning"
      case 12..<17: return "Good afternoon"
      default: return "Good evening"
    }
  }
}
