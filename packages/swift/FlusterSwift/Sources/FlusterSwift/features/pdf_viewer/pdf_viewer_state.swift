//
//  pdf_viewer_state.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import Foundation
import Observation

/// Which PDF is open in the viewer, and how much room it takes.
///
/// Opened from a citation's PDF link (see `FlusterPdfLink`), which the webview containers route
/// to `open(url:)`. Pages that can show the viewer mark themselves with `.pdfViewerHost(…)`; when
/// none is on screen (note details, say), `.pdfViewerFallback()` at the app's root shows it in a
/// sheet instead.
@MainActor
@Observable
public final class PdfViewerState {
  public static let shared = PdfViewerState()

  /// Where the viewer sits beside the editor.
  public enum Layout: Sendable {
    /// In place of the preview, so the note stays editable beside the PDF. The default.
    case preview
    /// Across the whole page, editor included.
    case fullWidth
  }

  /// The open PDF's `PdfModel.id`, or `nil` when the viewer is closed.
  public private(set) var pdfId: String?
  public private(set) var layout: Layout = .preview
  /// Markup mode: the PDF's pages are editable with Apple's markup tools. Kept here rather than
  /// in the panel, so it survives the panel moving between the preview's place and full width.
  public var isMarkingUp = false
  /// How many hosts are on screen.
  private var hostCount = 0
  /// Bumped when a link asks for a page, so an open viewer turns to `page(for:)`.
  public private(set) var pageRequest = 0
  /// The page each PDF was last on, so it reopens there (and stays there when the panel moves
  /// between the preview's place and the full width).
  @ObservationIgnored private var lastPage: [String: Int] = [:]

  public init() {}

  public var isOpen: Bool { pdfId != nil }
  /// True when a page that shows the viewer is on screen.
  public var hasHost: Bool { hostCount > 0 }

  /// Opens a PDF, in place of the preview.
  public func open(pdfId: String) {
    if self.pdfId != pdfId { isMarkingUp = false }
    self.pdfId = pdfId
    layout = .preview
  }

  /// Opens the PDF a `fluster-pdf://` link names, at its page if it names one. False (and does
  /// nothing) for any other link.
  @discardableResult
  public func open(url: URL) -> Bool {
    guard let id = FlusterPdfLink.pdfId(from: url) else { return false }
    if let page = FlusterPdfLink.page(from: url) {
      open(pdfId: id, page: page)
    } else {
      open(pdfId: id)
    }
    return true
  }

  /// Opens a PDF at a page (from 0), or turns to it if the PDF is already open.
  public func open(pdfId: String, page: Int) {
    lastPage[pdfId] = page
    open(pdfId: pdfId)
    pageRequest += 1
  }

  public func close() {
    pdfId = nil
    layout = .preview
    isMarkingUp = false
  }

  /// Switches between the preview's place and the full width.
  public func toggleExpanded() {
    layout = layout == .preview ? .fullWidth : .preview
  }

  func page(for pdfId: String) -> Int { lastPage[pdfId] ?? 0 }
  func setPage(_ page: Int, for pdfId: String) { lastPage[pdfId] = page }

  func hostAppeared() { hostCount += 1 }
  func hostDisappeared() { hostCount = max(0, hostCount - 1) }
}
