//
//  pdf_markup_sync.swift
//  FlusterData
//
//  Syncs the markup on PDF pages, one record per marked-up page. The PDF itself syncs
//  separately (`PdfSync`) and never changes when it's marked up.
//

import Foundation
import SwiftData

public struct PdfMarkupPayload: SyncPayload {
  public var id: String
  /// The PDF the page belongs to.
  public var pdfID: String
  public var pageIndex: Int
  public var data: Data
  /// Shown by devices whose PaperKit can't read `data` yet.
  public var thumbnail: Data?
  public var pageWidth: Double
  public var pageHeight: Double
  public var indexableText: String?
  public var ctime: Double
  public var utime: Double
}

/// A page's markup together with its PDF, which the record needs to name.
public struct OwnedPdfMarkup {
  public let markup: PdfMarkupModel
  public let pdf: PdfModel
}

public enum PdfMarkupSync: SyncRecordType {
  public typealias Model = OwnedPdfMarkup
  public typealias Payload = PdfMarkupPayload

  public static let typeName = "PdfMarkup"

  public static func allModels(in context: ModelContext) throws -> [OwnedPdfMarkup] {
    try context.fetch(FetchDescriptor<PdfMarkupModel>()).compactMap { markup in
      markup.pdf.map { OwnedPdfMarkup(markup: markup, pdf: $0) }
    }
  }

  public static func model(withID id: String, in context: ModelContext) throws -> OwnedPdfMarkup? {
    var descriptor = FetchDescriptor<PdfMarkupModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    guard let markup = try context.fetch(descriptor).first, let pdf = markup.pdf else { return nil }
    return OwnedPdfMarkup(markup: markup, pdf: pdf)
  }

  public static func id(of model: OwnedPdfMarkup) -> String { model.markup.id }

  public static func modifiedAt(of model: OwnedPdfMarkup) -> Date { model.markup.utime }

  public static func payload(of model: OwnedPdfMarkup) -> PdfMarkupPayload {
    let markup = model.markup
    return PdfMarkupPayload(
      id: markup.id, pdfID: model.pdf.id, pageIndex: markup.pageIndex, data: markup.data,
      thumbnail: markup.thumbnail, pageWidth: markup.pageWidth, pageHeight: markup.pageHeight,
      indexableText: markup.indexableText, ctime: SyncCoding.time(markup.ctime),
      utime: SyncCoding.time(markup.utime))
  }

  /// Hashes the raw bytes rather than the JSON payload, which would base64 every drawing on
  /// every sync.
  public static func fingerprint(of model: OwnedPdfMarkup) throws -> String {
    let markup = model.markup
    let metadata = [
      model.pdf.id, "\(markup.pageIndex)", "\(markup.pageWidth)", "\(markup.pageHeight)",
      markup.indexableText ?? "", "\(SyncCoding.time(markup.ctime))",
      "\(SyncCoding.time(markup.utime))"
    ].joined(separator: "|")
    return SyncCoding.sha256([Data(metadata.utf8), markup.data, markup.thumbnail ?? Data()])
  }

  public static func insert(_ payload: PdfMarkupPayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    guard let pdf = try PdfSync.model(withID: payload.pdfID, in: sync.modelContext) else {
      return sync.willArrive(PdfSync.self, id: payload.pdfID) ? .deferred : .skipped
    }
    let markup = PdfMarkupModel(
      pdfId: payload.pdfID, pageIndex: payload.pageIndex, data: payload.data,
      pageSize: CGSize(width: payload.pageWidth, height: payload.pageHeight))
    // The id is derived from the PDF and page, but keep the sender's in case that ever changes.
    markup.id = payload.id
    apply(payload, to: markup)
    sync.modelContext.insert(markup)
    pdf.markups.append(markup)
    return .applied
  }

  public static func update(
    _ model: OwnedPdfMarkup, with payload: PdfMarkupPayload, in sync: SyncApplyContext
  ) throws -> SyncApplyOutcome {
    apply(payload, to: model.markup)
    return .applied
  }

  public static func delete(_ model: OwnedPdfMarkup, in context: ModelContext) {
    model.pdf.markups.removeAll { $0.id == model.markup.id }
    context.delete(model.markup)
  }

  private static func apply(_ payload: PdfMarkupPayload, to markup: PdfMarkupModel) {
    if markup.data != payload.data { markup.data = payload.data }
    if markup.thumbnail != payload.thumbnail { markup.thumbnail = payload.thumbnail }
    markup.pageIndex = payload.pageIndex
    markup.pageWidth = payload.pageWidth
    markup.pageHeight = payload.pageHeight
    markup.indexableText = payload.indexableText
    markup.ctime = SyncCoding.date(payload.ctime)
    markup.utime = SyncCoding.date(payload.utime)
  }
}
