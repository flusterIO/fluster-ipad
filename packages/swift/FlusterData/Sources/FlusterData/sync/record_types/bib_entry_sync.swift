//
//  bib_entry_sync.swift
//  FlusterData
//
//  Syncs bibliography entries. The BibTeX string is the entry; its citation key and
//  title are derived from it, and its formatted citation is rebuilt on each device.
//

import Foundation
import SwiftData

public struct BibEntryPayload: SyncPayload {
  public var id: String
  /// The BibTeX source.
  public var data: String
  public var ctime: Double
  public var utime: Double
  /// The attached PDF, if any.
  public var pdfID: String?
}

public enum BibEntrySync: SyncRecordType {
  public typealias Model = BibEntryModel
  public typealias Payload = BibEntryPayload

  public static let typeName = "BibEntry"

  public static func allModels(in context: ModelContext) throws -> [BibEntryModel] {
    try context.fetch(FetchDescriptor<BibEntryModel>())
  }

  public static func model(withID id: String, in context: ModelContext) throws -> BibEntryModel? {
    var descriptor = FetchDescriptor<BibEntryModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  public static func id(of model: BibEntryModel) -> String { model.id }

  public static func modifiedAt(of model: BibEntryModel) -> Date { model.utime }

  public static func payload(of entry: BibEntryModel) -> BibEntryPayload {
    BibEntryPayload(
      id: entry.id, data: entry.data, ctime: SyncCoding.time(entry.ctime),
      utime: SyncCoding.time(entry.utime), pdfID: entry.pdf?.id)
  }

  /// Citation keys are unique on each device. When this device already has an entry
  /// with the incoming key under another id (both devices added the same reference),
  /// the incoming record updates that entry instead of creating a second one. The
  /// incoming id then has no local model of its own, which the engine records.
  public static func insert(_ payload: BibEntryPayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    let context = sync.modelContext
    let candidate = BibEntryModel(id: payload.id, data: payload.data, notes: [])
    if let key = candidate.citationKey,
      let existing = try BibEntryModel.fetchFirst(citationKey: key, in: context)
    {
      return try apply(payload, to: existing, in: sync)
    }
    context.insert(candidate)
    return try apply(payload, to: candidate, in: sync)
  }

  public static func update(_ entry: BibEntryModel, with payload: BibEntryPayload, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    try apply(payload, to: entry, in: sync)
  }

  public static func delete(_ entry: BibEntryModel, in context: ModelContext) {
    context.delete(entry)
  }

  public static func resolveLinks(
    of entry: BibEntryModel, from payload: BibEntryPayload, in sync: SyncApplyContext
  ) throws -> Bool {
    guard let pdfID = payload.pdfID, entry.pdf?.id != pdfID else { return true }
    if let pdf = try PdfSync.model(withID: pdfID, in: sync.modelContext) {
      entry.pdf = pdf
      return true
    }
    return !sync.willArrive(PdfSync.self, id: pdfID)
  }

  private static func apply(_ payload: BibEntryPayload, to entry: BibEntryModel, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    // Setting `data` re-derives the citation key and title; it also stamps `utime`,
    // which is then set back to the synced value.
    if entry.data != payload.data { entry.data = payload.data }
    entry.ctime = SyncCoding.date(payload.ctime)
    entry.utime = SyncCoding.date(payload.utime)

    guard let pdfID = payload.pdfID else {
      entry.pdf = nil
      return .applied
    }
    if let pdf = try PdfSync.model(withID: pdfID, in: sync.modelContext) {
      entry.pdf = pdf
      return .applied
    }
    return sync.willArrive(PdfSync.self, id: pdfID) ? .appliedWithMissingLinks : .applied
  }
}
