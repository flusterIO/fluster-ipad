//
//  pdf_kit_view.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import Observation
import PDFKit
import SwiftUI

/// Drives a `PdfKitView`: the current page, zoom and search. The panel's controls call it; the
/// view keeps `currentPage` up to date as the user scrolls.
@MainActor
@Observable
public final class PdfViewController {
  @ObservationIgnored weak var pdfView: PDFView?
  /// The view controller showing the document and its markup.
  @ObservationIgnored weak var host: PdfDocumentViewController?

  /// The page on screen, from 0.
  public private(set) var currentPage = 0
  public private(set) var pageCount = 0
  /// Matches for the last search, in document order.
  public private(set) var searchResults: [PDFSelection] = []
  /// The match that's selected, from 0.
  public private(set) var searchIndex = 0
  /// The selected text, ready to quote. `nil` when no text is selected.
  public private(set) var selectedQuote: PdfQuote?
  /// What to do with the selection, from the PDF's context menu: the panel adds the quote to the
  /// note or copies it.
  @ObservationIgnored public var onQuoteAction: ((QuoteAction) -> Void)?

  /// A quote action from the PDF's context menu.
  public enum QuoteAction: Sendable {
    case addToNote
    case copy
  }

  public init() {}

  var document: PDFDocument? { pdfView?.document }

  // MARK: Pages

  public func goToPage(_ index: Int) {
    guard let document, index >= 0, index < document.pageCount,
      let page = document.page(at: index)
    else { return }
    pdfView?.go(to: page)
  }

  public func nextPage() { goToPage(currentPage + 1) }
  public func previousPage() { goToPage(currentPage - 1) }

  // MARK: Zoom

  public func zoomIn() { pdfView?.zoomIn(nil) }
  public func zoomOut() { pdfView?.zoomOut(nil) }

  /// Fits the page width to the view again, and keeps fitting as the view resizes.
  public func zoomToFit() {
    guard let pdfView else { return }
    pdfView.autoScales = true
    pdfView.scaleFactor = pdfView.scaleFactorForSizeToFit
  }

  // MARK: Search

  /// Finds every match for `text` (ignoring case) and shows the first. An empty string clears the
  /// search.
  public func search(_ text: String) {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let document, !query.isEmpty else {
      clearSearch()
      return
    }
    searchResults = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
    searchIndex = 0
    showSearchResult()
  }

  public func nextResult() {
    guard !searchResults.isEmpty else { return }
    searchIndex = (searchIndex + 1) % searchResults.count
    showSearchResult()
  }

  public func previousResult() {
    guard !searchResults.isEmpty else { return }
    searchIndex = (searchIndex - 1 + searchResults.count) % searchResults.count
    showSearchResult()
  }

  public func clearSearch() {
    searchResults = []
    searchIndex = 0
    pdfView?.highlightedSelections = nil
    pdfView?.clearSelection()
  }

  private func showSearchResult() {
    guard let pdfView, searchResults.indices.contains(searchIndex) else {
      pdfView?.highlightedSelections = nil
      return
    }
    let selection = searchResults[searchIndex]
    pdfView.highlightedSelections = searchResults
    pdfView.setCurrentSelection(selection, animate: true)
    pdfView.go(to: selection)
  }

  // MARK: Markup

  /// The document with every page's markup drawn onto it, for sharing outside Fluster.
  public func flattenedPDF() async -> Data? {
    await host?.flattenedPDF()
  }

  /// Deletes the markup on every page.
  public func clearAllMarkup() {
    host?.clearAllMarkup()
  }

  // MARK: From the view

  func attach(_ view: PDFView, host: PdfDocumentViewController) {
    pdfView = view
    self.host = host
    documentChanged()
  }

  func documentChanged() {
    pageCount = pdfView?.document?.pageCount ?? 0
    searchResults = []
    searchIndex = 0
    selectedQuote = nil
    pageChanged()
  }

  func selectionChanged() {
    guard let pdfView, let document = pdfView.document, let selection = pdfView.currentSelection
    else {
      selectedQuote = nil
      return
    }
    let quote = PdfQuote(selection: selection, in: document)
    if quote != selectedQuote {
      selectedQuote = quote
    }
  }

  func pageChanged() {
    guard let pdfView, let page = pdfView.currentPage, let document = pdfView.document else {
      currentPage = 0
      return
    }
    currentPage = document.index(for: page)
  }
}

/// A PDF in SwiftUI: PDFKit's view with PaperKit markup on its pages (see
/// `PdfDocumentViewController`).
struct PdfKitView {
  let document: PDFDocument
  /// The stored PDF, whose pages' markup is loaded and saved.
  let pdf: PdfModel
  let controller: PdfViewController
  /// The page to show first, from 0.
  var initialPage: Int = 0
  var isMarkingUp: Bool
  var showsMarkup: Bool
  /// Changes whenever any page's stored markup does, so edits synced from another device show.
  var markupStamp: [String]
  /// Set while a page shows markup from a newer PaperKit (read-only).
  @Binding var hasNewerMarkup: Bool

  final class Coordinator {
    var markupStamp: [String] = []
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  @MainActor
  private func makeController(_ context: Context) -> PdfDocumentViewController {
    let store = PdfMarkupStore(pdf: pdf, modelContext: context.environment.modelContext)
    let host = PdfDocumentViewController(controller: controller, store: store)
    let binding = $hasNewerMarkup
    host.onNewerMarkupChange = { hasNewer in
      // Reported while SwiftUI updates the view: apply it after.
      Task { @MainActor in binding.wrappedValue = hasNewer }
    }
    context.coordinator.markupStamp = markupStamp
    return host
  }

  @MainActor
  private func update(_ host: PdfDocumentViewController, _ context: Context) {
    host.loadViewIfNeeded()
    host.show(document: document, initialPage: initialPage)
    host.setShowsMarkup(showsMarkup)
    host.setMarkingUp(isMarkingUp)
    if context.coordinator.markupStamp != markupStamp {
      context.coordinator.markupStamp = markupStamp
      host.refreshFromStore()
    }
  }
}

#if os(macOS)
  extension PdfKitView: NSViewControllerRepresentable {
    func makeNSViewController(context: Context) -> PdfDocumentViewController {
      makeController(context)
    }

    func updateNSViewController(_ host: PdfDocumentViewController, context: Context) {
      update(host, context)
    }

    static func dismantleNSViewController(_ host: PdfDocumentViewController, coordinator: Coordinator) {
      host.finishEditing()
    }
  }
#else
  extension PdfKitView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PdfDocumentViewController {
      makeController(context)
    }

    func updateUIViewController(_ host: PdfDocumentViewController, context: Context) {
      update(host, context)
    }

    static func dismantleUIViewController(_ host: PdfDocumentViewController, coordinator: Coordinator) {
      host.finishEditing()
    }
  }
#endif
