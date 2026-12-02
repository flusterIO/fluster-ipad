//
//  pdf_sync.swift
//  FlusterData
//
//  Syncs stored PDFs. Which bibliography entry a PDF belongs to travels with the entry
//  (`BibEntryPayload.pdfID`).
//

import Foundation
import SwiftData

public struct PdfPayload: SyncPayload {
  public var id: String
  public var data: Data
  public var fileName: String?
  public var title: String?
  public var contentHash: String?
  public var ctime: Double
  public var utime: Double
}

public enum PdfSync: SyncRecordType {
  public typealias Model = PdfModel
  public typealias Payload = PdfPayload

  public static let typeName = "Pdf"

  public static func allModels(in context: ModelContext) throws -> [PdfModel] {
    try context.fetch(FetchDescriptor<PdfModel>())
  }

  public static func model(withID id: String, in context: ModelContext) throws -> PdfModel? {
    var descriptor = FetchDescriptor<PdfModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  public static func id(of model: PdfModel) -> String { model.id }

  public static func modifiedAt(of model: PdfModel) -> Date { model.utime }

  public static func payload(of pdf: PdfModel) -> PdfPayload {
    PdfPayload(
      id: pdf.id, data: pdf.data, fileName: pdf.fileName, title: pdf.title,
      contentHash: pdf.contentHash, ctime: SyncCoding.time(pdf.ctime),
      utime: SyncCoding.time(pdf.utime))
  }

  /// Hashes the raw bytes rather than the JSON payload, which would base64 the
  /// document on every sync.
  public static func fingerprint(of pdf: PdfModel) throws -> String {
    let metadata = [
      pdf.fileName ?? "", pdf.title ?? "", pdf.contentHash ?? "",
      "\(SyncCoding.time(pdf.ctime))", "\(SyncCoding.time(pdf.utime))"
    ].joined(separator: "|")
    return SyncCoding.sha256([Data(metadata.utf8), pdf.data])
  }

  public static func insert(_ payload: PdfPayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    let pdf = PdfModel(
      id: payload.id, data: payload.data, fileName: payload.fileName, title: payload.title,
      contentHash: payload.contentHash, ctime: SyncCoding.date(payload.ctime),
      utime: SyncCoding.date(payload.utime))
    sync.modelContext.insert(pdf)
    return .applied
  }

  public static func update(_ pdf: PdfModel, with payload: PdfPayload, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    if pdf.data != payload.data {
      pdf.replaceData(payload.data, contentHash: payload.contentHash)
    }
    pdf.fileName = payload.fileName
    pdf.title = payload.title
    pdf.contentHash = payload.contentHash
    pdf.ctime = SyncCoding.date(payload.ctime)
    pdf.utime = SyncCoding.date(payload.utime)
    return .applied
  }

  public static func delete(_ pdf: PdfModel, in context: ModelContext) {
    context.delete(pdf)
  }
}
