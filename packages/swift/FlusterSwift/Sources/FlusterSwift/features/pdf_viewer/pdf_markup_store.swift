//
//  pdf_markup_store.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import Foundation
import PDFKit
import PaperKit
import SwiftData

/// Loads and saves the PaperKit markup on one PDF's pages (`PdfMarkupModel`), for the viewer.
///
/// Edits are saved shortly after the person pauses (and right away when they leave markup mode or
/// the page scrolls away), so a stroke never waits on encoding. Until then the latest markup is
/// kept in memory, so a page that scrolls back into view shows it.
@MainActor
final class PdfMarkupStore {
  /// What a page has.
  enum PageContent {
    /// No markup yet.
    case none
    /// Markup this device can show and edit.
    case markup(PaperMarkup)
    /// Markup from a newer PaperKit, shown read-only from its thumbnail.
    case newer(thumbnail: CGImage?)
  }

  let pdf: PdfModel
  let modelContext: ModelContext
  /// How long after the last change a page is saved.
  private let saveDelay: Duration = .milliseconds(800)

  /// Markup changed but not saved yet, by page.
  private var unsaved: [Int: (markup: PaperMarkup, pageSize: CGSize)] = [:]
  private var saveTasks: [Int: Task<Void, Never>] = [:]
  /// The stored bytes each page was last loaded from or saved as, to notice edits from other
  /// devices.
  private var knownData: [Int: Data?] = [:]

  init(pdf: PdfModel, modelContext: ModelContext) {
    self.pdf = pdf
    self.modelContext = modelContext
  }

  // MARK: Loading

  func content(forPage pageIndex: Int) -> PageContent {
    if let pending = unsaved[pageIndex] {
      return .markup(pending.markup)
    }
    guard let record = pdf.markup(forPage: pageIndex) else {
      knownData[pageIndex] = .some(nil)
      return .none
    }
    knownData[pageIndex] = record.data
    if let markup = try? PaperMarkup(dataRepresentation: record.data) {
      return .markup(markup)
    }
    // Written by a newer PaperKit (or damaged): show what it looked like.
    return .newer(thumbnail: record.thumbnail.flatMap(PdfMarkupRendering.cgImage(fromPNG:)))
  }

  /// The page's markup if it changed in the store since this store last loaded or saved it (an
  /// edit synced from another device). `nil` when it didn't, or while this device has unsaved
  /// changes to the page, which win.
  func externalChange(forPage pageIndex: Int) -> PageContent? {
    guard unsaved[pageIndex] == nil, saveTasks[pageIndex] == nil,
      let known = knownData[pageIndex]
    else { return nil }
    let current = pdf.markup(forPage: pageIndex)?.data
    guard current != known else { return nil }
    return content(forPage: pageIndex)
  }

  // MARK: Saving

  /// Saves the page after a short pause. A later change to the same page restarts the wait.
  func markupChanged(_ markup: PaperMarkup, pageIndex: Int, pageSize: CGSize) {
    unsaved[pageIndex] = (markup, pageSize)
    saveTasks[pageIndex]?.cancel()
    saveTasks[pageIndex] = Task { [weak self, saveDelay] in
      try? await Task.sleep(for: saveDelay)
      guard !Task.isCancelled else { return }
      await self?.save(pageIndex: pageIndex)
    }
  }

  /// Saves every page with unsaved changes now.
  func saveAll() async {
    for pageIndex in Array(unsaved.keys) {
      saveTasks[pageIndex]?.cancel()
      await save(pageIndex: pageIndex)
    }
  }

  /// Saves one page now, if it has unsaved changes.
  func save(pageIndex: Int) async {
    saveTasks[pageIndex] = nil
    guard let pending = unsaved[pageIndex] else { return }
    let markup = pending.markup
    let pageSize = pending.pageSize
    let data: Data?
    let thumbnail: Data?
    if PdfMarkupRendering.isEmpty(markup) {
      data = nil
      thumbnail = nil
    } else {
      do {
        data = try await markup.dataRepresentation()
      } catch {
        // Keep it unsaved, so the next change (or leaving markup mode) tries again.
        FlusterLogger(.mainApp, .devOnly).log(
          "Couldn't encode the markup on page \(pageIndex + 1): \(error.localizedDescription)",
          .error)
        return
      }
      thumbnail = await PdfMarkupRendering.thumbnailPNG(for: markup, pageSize: pageSize)
    }
    // A newer change arrived while encoding: it saves itself.
    guard unsaved[pageIndex]?.markup == markup else { return }
    unsaved[pageIndex] = nil
    await pdf.setMarkup(
      pageIndex: pageIndex, data: data, thumbnail: thumbnail, pageSize: pageSize,
      indexableText: markup.indexableContent, in: modelContext)
    knownData[pageIndex] = .some(data)
  }

  /// Deletes the markup on every page.
  func clearAll() {
    for task in saveTasks.values { task.cancel() }
    saveTasks.removeAll()
    unsaved.removeAll()
    pdf.clearMarkup(in: modelContext)
    knownData.removeAll()
  }

  // MARK: Export

  /// The document with every page's markup drawn onto it, unsaved changes included.
  func flattenedPDF(document: PDFDocument) async -> Data? {
    var pages: [Int: PdfMarkupRendering.PageMarkup] = [:]
    for record in pdf.markups {
      if let markup = try? PaperMarkup(dataRepresentation: record.data) {
        pages[record.pageIndex] = .markup(markup)
      } else if let png = record.thumbnail, let image = PdfMarkupRendering.cgImage(fromPNG: png) {
        pages[record.pageIndex] = .image(image)
      }
    }
    for (pageIndex, pending) in unsaved {
      pages[pageIndex] = .markup(pending.markup)
    }
    return await PdfMarkupRendering.flattenedPDF(document: document, markups: pages)
  }
}
