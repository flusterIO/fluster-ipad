//
//  pdf_model_markup.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import Foundation
import SwiftData

extension PdfModel {
  /// The markup on a page, if it has any.
  public func markup(forPage pageIndex: Int) -> PdfMarkupModel? {
    markups.first { $0.pageIndex == pageIndex }
  }

  /// True when any page has markup.
  public var hasMarkup: Bool { !markups.isEmpty }

  /// Saves a page's markup, creating its record the first time. Pass `nil` for `data` when the
  /// page's markup is now empty: its record is deleted, so blank pages don't sync.
  ///
  /// Does nothing when `data` and `thumbnail` are what's already stored, so re-saving unchanged
  /// markup never bumps `utime` (which would make this device win a sync it shouldn't).
  @discardableResult
  public func setMarkup(
    pageIndex: Int,
    data: Data?,
    thumbnail: Data?,
    pageSize: CGSize,
    indexableText: String?,
    in modelContext: ModelContext,
    now: Date = .now
  ) -> PdfMarkupModel? {
    let existing = markup(forPage: pageIndex)
    guard let data else {
      if let existing {
        markups.removeAll { $0.id == existing.id }
        modelContext.delete(existing)
      }
      return nil
    }
    if let existing {
      guard existing.data != data || existing.thumbnail != thumbnail else { return existing }
      existing.data = data
      existing.thumbnail = thumbnail
      existing.pageWidth = pageSize.width
      existing.pageHeight = pageSize.height
      existing.indexableText = indexableText
      existing.utime = now
      return existing
    }
    let record = PdfMarkupModel(
      pdfId: id, pageIndex: pageIndex, data: data, thumbnail: thumbnail, pageSize: pageSize,
      indexableText: indexableText, ctime: now, utime: now)
    modelContext.insert(record)
    markups.append(record)
    return record
  }

  /// Deletes the markup on every page.
  public func clearMarkup(in modelContext: ModelContext) {
    let all = markups
    markups.removeAll()
    for record in all {
      modelContext.delete(record)
    }
  }

  /// The text PaperKit recognized in the markup, page by page, for search.
  public var markupIndexableText: String {
    markups.sorted { $0.pageIndex < $1.pageIndex }
      .compactMap(\.indexableText)
      .filter { !$0.isEmpty }
      .joined(separator: "\n")
  }
}
