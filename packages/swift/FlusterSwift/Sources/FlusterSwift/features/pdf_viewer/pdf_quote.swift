//
//  pdf_quote.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import Foundation
import PDFKit

/// Text selected in a PDF, with where it came from: the material for a quote in a note.
public struct PdfQuote: Equatable, Sendable {
  /// The selected text, cleaned up (see `cleaned(_:)`).
  public let text: String
  /// The first page the selection is on, from 0.
  public let pageIndex: Int
  /// The pages' printed numbers, e.g. "769" in a journal article, or their 1-based positions when
  /// the PDF doesn't label its pages. One per page the selection spans.
  public let pageLabels: [String]

  /// The quote from a PDF selection. `nil` when the selection has no text.
  @MainActor
  public init?(selection: PDFSelection, in document: PDFDocument) {
    let text = Self.cleaned(selection.string ?? "")
    guard !text.isEmpty else { return nil }
    let pages = selection.pages
      .map { (index: document.index(for: $0), page: $0) }
      .sorted { $0.index < $1.index }
    guard let first = pages.first else { return nil }
    self.text = text
    self.pageIndex = first.index
    self.pageLabels = pages.map { page in
      let label = page.page.label?.trimmingCharacters(in: .whitespaces) ?? ""
      return label.isEmpty ? String(page.index + 1) : label
    }
  }

  public init(text: String, pageIndex: Int, pageLabels: [String]) {
    self.text = text
    self.pageIndex = pageIndex
    self.pageLabels = pageLabels
  }

  /// "p. 769", or "pp. 769–770" across pages.
  public var pageReference: String {
    guard let first = pageLabels.first else { return "" }
    if let last = pageLabels.last, last != first {
      return "pp. \(first)–\(last)"
    }
    return "p. \(first)"
  }

  /// The quote as Conundrum source: a block quote, then a line crediting the source with a
  /// citation (when the PDF belongs to a bibliography entry) and a page link that reopens the PDF
  /// at that page.
  ///
  /// ```
  /// > The laws of physics must be of such a nature that they apply to systems of reference in
  /// > any kind of motion.
  /// >
  /// > — [[cite:einstein1916]], [p. 769](fluster-pdf://open?id=…&page=2)
  /// ```
  public func conundrumSource(citationKey: String?, sourceTitle: String, pdfId: String) -> String {
    let body = text.components(separatedBy: "\n\n")
      .map { "> " + $0 }
      .joined(separator: "\n>\n")
    let source: String
    if let key = citationKey?.trimmingCharacters(in: .whitespaces), !key.isEmpty {
      source = "[[cite:\(key)]]"
    } else {
      source = "_\(Self.escapingMarkdown(sourceTitle))_"
    }
    let page: String
    if let url = FlusterPdfLink.url(pdfId: pdfId, page: pageIndex) {
      page = "[\(pageReference)](\(url.absoluteString))"
    } else {
      page = pageReference
    }
    return "\(body)\n>\n> — \(source), \(page)"
  }

  /// PDF text as prose: compatibility characters folded (ligatures like "ﬁ"), words broken across
  /// lines rejoined, single line breaks turned into spaces, paragraphs (blank lines) kept, and
  /// runs of spaces collapsed.
  public static func cleaned(_ raw: String) -> String {
    var text = raw.precomposedStringWithCompatibilityMapping
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\u{00AD}", with: "")  // Soft hyphens.
    // "relativ-\nity" → "relativity". A hyphen before a capital ("Navier-\nStokes") is kept,
    // joined without a space.
    text = text.replacingOccurrences(
      of: #"(\p{Ll})-\n(\p{Ll})"#, with: "$1$2", options: .regularExpression)
    text = text.replacingOccurrences(
      of: #"(\p{L})-\n(\p{Lu})"#, with: "$1-$2", options: .regularExpression)
    // Paragraphs: two or more line breaks. Everything else: one space.
    let paragraphs = text.components(separatedBy: .newlines)
      .split(whereSeparator: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
      .map { lines in
        lines.joined(separator: " ")
          .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
          .trimmingCharacters(in: .whitespaces)
      }
      .filter { !$0.isEmpty }
    return paragraphs.joined(separator: "\n\n")
  }

  private static func escapingMarkdown(_ s: String) -> String {
    s.replacingOccurrences(of: "_", with: "\\_").replacingOccurrences(of: "*", with: "\\*")
  }
}
