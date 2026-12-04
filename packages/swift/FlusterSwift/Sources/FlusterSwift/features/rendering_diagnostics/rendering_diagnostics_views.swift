//
//  rendering_diagnostics_views.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

// MARK: Row

/// One rendering problem: a severity icon, the summary, where it is in the note, and the full
/// message in monospace (long messages collapse to a few lines). Select text to copy part of it,
/// or use the context menu to copy all of it.
public struct RenderingDiagnosticRow: View {
  let diagnostic: RenderingDiagnostic
  /// The note's text, to turn the problem's position into a line and column.
  let noteBody: String?
  @State private var isExpanded = false

  /// Details longer than this many lines start collapsed.
  private static let collapsedLineLimit = 4

  public init(diagnostic: RenderingDiagnostic, noteBody: String? = nil) {
    self.diagnostic = diagnostic
    self.noteBody = noteBody
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: diagnostic.severity.systemImage)
        .foregroundStyle(diagnostic.severity.tint)
        .imageScale(.medium)
        .accessibilityLabel(diagnostic.severity.label)
      VStack(alignment: .leading, spacing: 4) {
        Text(Self.inlineMarkdown(diagnostic.title))
          .font(.body.weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
        if let caption {
          Text(caption)
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        if let details = diagnostic.details {
          Text(details)
            .font(.system(.callout, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(isExpanded ? nil : Self.collapsedLineLimit)
            .fixedSize(horizontal: false, vertical: true)
          if Self.isLong(details) {
            Button(isExpanded ? "Show Less" : "Show More") {
              withAnimation(.snappy) { isExpanded.toggle() }
            }
            .buttonStyle(.borderless)
            .font(.caption.weight(.medium))
          }
        }
      }
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 4)
    .contentShape(Rectangle())
    .contextMenu {
      Button("Copy", systemImage: "doc.on.doc") {
        copyToPasteboard(diagnostic.copyableText)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// "Line 4, column 2", and a note when the preview is out of date.
  private var caption: String? {
    var parts: [String] = []
    if let body = noteBody, let location = diagnostic.location(in: body) {
      parts.append("Line \(location.line), column \(location.column)")
    }
    if diagnostic.isFatal {
      parts.append("The preview shows the last version that rendered")
    }
    return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
  }

  private static func isLong(_ details: String) -> Bool {
    details.split(separator: "\n", omittingEmptySubsequences: false).count > collapsedLineLimit
      || details.count > 320
  }

  /// Conundrum titles may contain inline markdown (code spans, emphasis).
  static func inlineMarkdown(_ s: String) -> AttributedString {
    (try? AttributedString(
      markdown: s,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(s)
  }
}

// MARK: List

/// A note's rendering problems, most serious first, or a calm empty state once it renders
/// cleanly. Used by the macOS panel and the iPad sheet.
public struct RenderingDiagnosticsList: View {
  let diagnostics: [RenderingDiagnostic]
  let noteBody: String?

  public init(diagnostics: [RenderingDiagnostic], noteBody: String? = nil) {
    self.diagnostics = diagnostics
    self.noteBody = noteBody
  }

  public var body: some View {
    Group {
      if diagnostics.isEmpty {
        ContentUnavailableView {
          Label("No Rendering Errors", systemImage: "checkmark.circle")
        } description: {
          Text("This note rendered without any problems.")
        }
      } else {
        List(diagnostics) { diagnostic in
          RenderingDiagnosticRow(diagnostic: diagnostic, noteBody: noteBody)
        }
        #if os(macOS)
          .listStyle(.inset)
        #else
          .listStyle(.insetGrouped)
        #endif
      }
    }
    .animation(.snappy, value: diagnostics.map(\.id))
  }
}

// MARK: Summary

/// Each severity with its count, like Xcode's activity area: "⛔ 2  ⚠ 1". Shows nothing when there
/// are no problems.
public struct RenderingDiagnosticsSummary: View {
  let diagnostics: [RenderingDiagnostic]

  public init(diagnostics: [RenderingDiagnostic]) {
    self.diagnostics = diagnostics
  }

  public var body: some View {
    HStack(spacing: 10) {
      ForEach(RenderingDiagnostic.counts(of: diagnostics), id: \.severity) { entry in
        HStack(spacing: 3) {
          Image(systemName: entry.severity.systemImage)
            .foregroundStyle(entry.severity.tint)
          Text(entry.count, format: .number)
            .monospacedDigit()
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(RenderingDiagnostic.summary(of: diagnostics))
  }
}

// MARK: Helpers

extension RenderingDiagnostic.Severity {
  /// The color the severity's icon is drawn in.
  public var tint: Color {
    switch self {
      case .error: .red
      case .warning: .orange
      case .suggestion: .indigo
      case .info: .blue
    }
  }

  fileprivate func phrase(_ count: Int) -> String {
    let noun: String
    switch self {
      case .error: noun = count == 1 ? "error" : "errors"
      case .warning: noun = count == 1 ? "warning" : "warnings"
      case .suggestion: noun = count == 1 ? "suggestion" : "suggestions"
      case .info: noun = count == 1 ? "note" : "notes"
    }
    return "\(count) \(noun)"
  }
}

extension RenderingDiagnostic {
  /// How many problems there are of one severity.
  public struct SeverityCount: Hashable, Sendable {
    public let severity: Severity
    public let count: Int
  }

  /// How many problems there are of each severity, most serious first, leaving out severities with
  /// none.
  public static func counts(of diagnostics: [RenderingDiagnostic]) -> [SeverityCount] {
    Severity.allCases.compactMap { severity in
      let n = diagnostics.filter { $0.severity == severity }.count
      return n == 0 ? nil : SeverityCount(severity: severity, count: n)
    }
  }

  /// "2 errors, 1 warning", or "No rendering errors".
  public static func summary(of diagnostics: [RenderingDiagnostic]) -> String {
    let parts = counts(of: diagnostics).map { $0.severity.phrase($0.count) }
    return parts.isEmpty ? "No rendering errors" : parts.joined(separator: ", ")
  }

  /// Every problem's text, separated by blank lines, for "Copy All".
  public static func copyableText(of diagnostics: [RenderingDiagnostic]) -> String {
    diagnostics.map { "\($0.severity.label): \($0.copyableText)" }.joined(separator: "\n\n")
  }
}

func copyToPasteboard(_ text: String) {
  #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  #else
    UIPasteboard.general.string = text
  #endif
}
