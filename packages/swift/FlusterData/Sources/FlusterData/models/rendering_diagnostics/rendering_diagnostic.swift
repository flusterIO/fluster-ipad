//
//  rendering_diagnostic.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import ConundrumSwift
import Foundation

/// One problem Conundrum found while rendering a note: a parse failure that stopped the note from
/// rendering, or a warning (a `Logic` block error, say) that it rendered around.
///
/// Built from the `ConundrumError`s in `MdxParsingResult.warnings` and from the
/// `ConundrumErrorVariant` that `runConundrum` throws. Shown by `RenderingDiagnosticsList` and
/// stored per note by `RenderingDiagnosticsStore`.
public struct RenderingDiagnostic: Identifiable, Hashable, Sendable {
  /// How serious a problem is, most serious first.
  public enum Severity: Int, Comparable, Sendable, CaseIterable {
    case error
    case warning
    case suggestion
    case info

    public static func < (lhs: Severity, rhs: Severity) -> Bool {
      lhs.rawValue < rhs.rawValue
    }

    /// "Error", "Warning", ….
    public var label: String {
      switch self {
        case .error: "Error"
        case .warning: "Warning"
        case .suggestion: "Suggestion"
        case .info: "Note"
      }
    }

    /// An SF Symbol for the severity.
    public var systemImage: String {
      switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .suggestion: "lightbulb.fill"
        case .info: "info.circle.fill"
      }
    }

    init(purpose: ConundrumErrorPurpose?) {
      switch purpose {
        case .warn: self = .warning
        case .suggest: self = .suggestion
        case .info: self = .info
        case .syntaxError, .configurationBug, .none: self = .error
      }
    }
  }

  /// Stable across renders of the same problem, so lists animate only what changed.
  public let id: String
  public let severity: Severity
  /// A short summary. May contain inline markdown (code spans, emphasis).
  public let title: String
  /// The full explanation, often a multi-line error message.
  public let details: String?
  /// Where in the note's body the problem is, as UTF-8 byte offsets, when Conundrum knows.
  public let span: Range<Int>?
  /// True when the problem stopped the note from rendering, so the preview is out of date.
  public let isFatal: Bool

  public init(
    severity: Severity, title: String, details: String? = nil, span: Range<Int>? = nil,
    isFatal: Bool = false
  ) {
    self.severity = severity
    self.title = title
    let trimmed = details?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.details = (trimmed?.isEmpty ?? true) ? nil : trimmed
    self.span = span
    self.isFatal = isFatal
    var hasher = Hasher()
    // `Hasher` is seeded per process, which is all a list identity needs.
    hasher.combine(severity)
    hasher.combine(title)
    hasher.combine(self.details)
    hasher.combine(span?.lowerBound)
    hasher.combine(isFatal)
    self.id = String(hasher.finalize())
  }

  /// A problem Conundrum reported with a message, details and position.
  public init(conundrumError e: ConundrumError, isFatal: Bool = false) {
    self.init(
      severity: isFatal ? .error : Severity(purpose: e.purpose),
      title: e.msg,
      details: e.details,
      span: e.pos.map { Int($0.start)..<Int(max($0.end, $0.start)) },
      isFatal: isFatal
    )
  }

  /// Why a render failed: anything `runConundrum` throws.
  public init(error: any Error) {
    guard let variant = error as? ConundrumErrorVariant else {
      self.init(
        severity: .error, title: "The note couldn't be rendered",
        details: error.localizedDescription, isFatal: true)
      return
    }
    if let e = variant.toConundrumError() {
      self.init(conundrumError: e, isFatal: true)
      return
    }
    let (title, details) = Self.describe(variant)
    self.init(severity: .error, title: title, details: details, isFatal: true)
  }

  /// The line and column (both from 1) where the problem starts in `body`, if it has a position.
  public func location(in body: String) -> (line: Int, column: Int)? {
    guard let span else { return nil }
    let utf8 = Array(body.utf8)
    guard span.lowerBound <= utf8.count else { return nil }
    let before = utf8[..<span.lowerBound]
    let line = before.reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
    let lineStart = before.lastIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? 0
    let column =
      String(decoding: utf8[lineStart..<span.lowerBound], as: UTF8.self).count + 1
    return (line, column)
  }

  /// The title and plain-text form together, for copying.
  public var copyableText: String {
    [title, details].compactMap { $0 }.joined(separator: "\n\n")
  }

  /// A readable title and explanation for errors that don't carry a `ConundrumError`.
  private static func describe(_ variant: ConundrumErrorVariant) -> (String, String?) {
    switch variant {
      case .MissingRequiredComponentProperty(let component, let key, let expected):
        return (
          "`\(componentName(component))` is missing `\(key)`",
          "Add a `\(key)` property: \(expected)."
        )
      case .InvalidComponentProperty(let component, let key, let expected, let received):
        return (
          "`\(componentName(component))` has an invalid `\(key)`",
          "Expected \(expected), but received \(received)."
        )
      case .FailToFindComponent(let name):
        return ("There's no component named `\(name)`", "Check the spelling and capitalization.")
      case .InvalidCssVariableSyntax(let s):
        return ("Invalid CSS variable", s)
      case .InvalidColor(let s):
        return ("Invalid color", s)
      case .MermaidError(let s):
        return ("A Mermaid diagram couldn't be drawn", s)
      case .EmojiRenderError(let s):
        return ("An emoji couldn't be rendered", s)
      case .InvalidBiblatex(let s):
        return ("Invalid BibLaTeX", s)
      case .InvalidCsl:
        return ("Invalid citation style", "The selected CSL file couldn't be read.")
      case .EmptyBibliography:
        return ("The bibliography is empty", "Add entries before citing them.")
      case .InvalidSettingKey(let s):
        return ("Unknown setting `\(s)`", nil)
      case .FrontMatterError:
        return ("Invalid front matter", "The YAML between the `---` lines at the top couldn't be read.")
      case .TerminatorNotFound:
        return ("Something was opened but never closed", "Check for a missing closing tag or delimiter.")
      case .TypeConversionError(let from, let to):
        return ("Couldn't convert a value", "Can't convert \(from) to \(to).")
      case .SerializationError(let entityName):
        return ("Couldn't serialize \(entityName)", nil)
      case .EnvVarNotFound(let v):
        return ("Missing environment variable", "\(v) isn't set.")
      case .WasmError(let s):
        return ("Rendering failed", s)
      default:
        return (
          "The note couldn't be rendered",
          "Conundrum reported \(String(describing: variant)). If this keeps happening, please file an issue."
        )
    }
  }

  /// `LinePlot` from `.userEmbedded(.linePlot)`.
  private static func componentName(_ name: AnyComponentName) -> String {
    let raw: String
    switch name {
      case .userEmbedded(let n): raw = String(describing: n)
      case .docs(let n): raw = String(describing: n)
      case .autoInserted(let n): raw = String(describing: n)
    }
    return raw.prefix(1).uppercased() + raw.dropFirst()
  }
}
