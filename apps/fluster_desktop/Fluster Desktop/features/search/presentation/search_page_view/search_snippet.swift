//
//  search_snippet.swift
//  Fluster
//

import SwiftUI

/// The passage around a search match, with every occurrence of the query highlighted.
enum SearchSnippet {
  private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  /// `nil` when `query` is blank or doesn't occur in `text`.
  static func make(from text: String, matching query: String, radius: Int = 90)
    -> AttributedString?
  {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty, let match = text.range(of: needle, options: options) else {
      return nil
    }
    let start =
      text.index(match.lowerBound, offsetBy: -radius, limitedBy: text.startIndex)
      ?? text.startIndex
    let end =
      text.index(match.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
    var excerpt = String(text[start..<end])
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    if start > text.startIndex { excerpt = "…" + excerpt }
    if end < text.endIndex { excerpt += "…" }

    var attributed = AttributedString(excerpt)
    var searchFrom = attributed.startIndex
    while searchFrom < attributed.endIndex,
      let range = attributed[searchFrom...].range(of: needle, options: options)
    {
      attributed[range].foregroundColor = .primary
      attributed[range].backgroundColor = Color.accentColor.opacity(0.28)
      attributed[range].font = Font.callout.weight(.semibold)
      searchFrom = range.upperBound
    }
    return attributed
  }
}
