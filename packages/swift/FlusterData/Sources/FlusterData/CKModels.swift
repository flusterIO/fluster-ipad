//
//  CKModels.swift
//  FlusterData
//
//  The records that actually travel through CloudKit. See `sync/README.md` for how
//  sync works as a whole.
//

import Foundation
import SwiftData

/// One synced model, as stored in CloudKit.
///
/// Every synced type shares this single record type: its payload is the model's
/// `SyncRecordType.Payload`, JSON encoded. Keeping one CloudKit-safe record type
/// (no relationships, no uniqueness constraints, every attribute defaulted) means
/// new synced types never need a CloudKit schema change.
@Model
public final class CKModelRecord {
  /// `<type>:<model id>`, e.g. `Note:4F1C…`. See `CKModels.recordID(type:id:)`.
  public var recordID: String = ""
  /// The `SyncRecordType.typeName` of the model this record holds.
  public var modelType: String = ""
  /// The model's payload, JSON encoded. Empty once the model is deleted.
  @Attribute(.externalStorage) public var payload: Data = Data()
  /// When the record was last written, by whichever device wrote it. Every write moves
  /// it forward; that is how other devices notice a change.
  public var updatedAt: Date = Date.distantPast
  /// Set when the model was deleted. The record is kept, as a tombstone, so that every
  /// device learns about the deletion.
  public var deletedAt: Date? = nil
  /// The `updatedAt` (seconds since 1970) of the newest version written by *another*
  /// device that this write builds on, or nil if it builds on none. A device that sees
  /// its own last write replaced by a record that doesn't build on it knows the two
  /// devices wrote at the same time, and treats it as a conflict instead of silently
  /// losing its change.
  public var basedOn: Double? = nil

  public init(
    recordID: String, modelType: String, payload: Data, updatedAt: Date = .now,
    deletedAt: Date? = nil, basedOn: Double? = nil
  ) {
    self.recordID = recordID
    self.modelType = modelType
    self.payload = payload
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
    self.basedOn = basedOn
  }

  /// True when this record says the model was deleted.
  public var isTombstone: Bool { deletedAt != nil }
}

public enum CKModels {
  public static var schema: Schema {
    Schema([CKModelRecord.self])
  }

  /// The CloudKit-backed store of `CKModelRecord`s. It is separate from the app's
  /// local store, which keeps relationships and uniqueness constraints that CloudKit
  /// can't hold.
  public static func makeContainer() throws -> ModelContainer {
    let configuration = ModelConfiguration(
      "FlusterCloudKit",
      schema: schema,
      cloudKitDatabase: .automatic
    )
    return try ModelContainer(for: schema, configurations: [configuration])
  }

  // MARK: - Record ids

  /// The record id a model of `type` with `id` is stored under.
  public static func recordID(type: String, id: String) -> String {
    "\(type):\(id)"
  }

  /// The model id inside a record id: everything after the first `:`.
  public static func modelID(fromRecordID recordID: String) -> String {
    guard let separator = recordID.firstIndex(of: ":") else { return recordID }
    return String(recordID[recordID.index(after: separator)...])
  }

  // MARK: - Reading

  /// The newest record of each record id for `modelType`.
  ///
  /// CloudKit-backed stores can't enforce uniqueness, so two devices that created the
  /// same record while offline leave two rows once they sync. The older rows are
  /// deleted here, so every record id resolves to a single row.
  public static func latestRecords(ofType modelType: String, in context: ModelContext) throws
    -> [CKModelRecord]
  {
    let rows = try context.fetch(
      FetchDescriptor<CKModelRecord>(
        predicate: #Predicate { $0.modelType == modelType },
        sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
    var newest: [String: CKModelRecord] = [:]
    var order: [String] = []
    for row in rows {
      if newest[row.recordID] == nil {
        newest[row.recordID] = row
        order.append(row.recordID)
      } else {
        context.delete(row)
      }
    }
    return order.compactMap { newest[$0] }
  }

  /// The newest record for `recordID`, or nil.
  public static func latestRecord(_ recordID: String, in context: ModelContext) throws
    -> CKModelRecord?
  {
    var descriptor = FetchDescriptor<CKModelRecord>(
      predicate: #Predicate { $0.recordID == recordID },
      sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  // MARK: - Writing

  /// Writes a record, creating it if needed, and returns the stored row.
  ///
  /// A write that changes nothing leaves the row untouched, so CloudKit uploads nothing.
  /// Otherwise `updatedAt` always moves forward, even if this device's clock is behind
  /// the device that wrote the record last; other devices rely on that to notice the change.
  @discardableResult
  public static func write(
    recordID: String, modelType: String, payload: Data, deletedAt: Date?, basedOn: Double? = nil,
    at time: Date, in context: ModelContext
  ) throws -> CKModelRecord {
    let rows = try context.fetch(
      FetchDescriptor<CKModelRecord>(
        predicate: #Predicate { $0.recordID == recordID },
        sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
    guard let existing = rows.first else {
      let record = CKModelRecord(
        recordID: recordID, modelType: modelType, payload: payload, updatedAt: time,
        deletedAt: deletedAt, basedOn: basedOn)
      context.insert(record)
      return record
    }
    for duplicate in rows.dropFirst() {
      context.delete(duplicate)
    }
    let unchanged =
      existing.modelType == modelType && existing.payload == payload
      && existing.isTombstone == (deletedAt != nil)
    if unchanged { return existing }
    existing.modelType = modelType
    existing.payload = payload
    existing.deletedAt = deletedAt
    existing.basedOn = basedOn
    existing.updatedAt = max(time, existing.updatedAt.addingTimeInterval(0.001))
    return existing
  }

  /// Removes every row for a record id. Sync never does this (it writes tombstones
  /// instead); it's here for maintenance and tests.
  public static func delete(recordID: String, in context: ModelContext) throws {
    try context.delete(
      model: CKModelRecord.self, where: #Predicate { $0.recordID == recordID })
  }
}
