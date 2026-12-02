//
//  sync_record_type.swift
//  FlusterData
//
//  The contract every synced model type implements. The engine (`SyncEngine`) only
//  talks to models through this protocol, so adding a synced type means writing one
//  conformance and listing it in `SyncEngine`.
//

import Foundation
import SwiftData

/// The outcome of applying a payload to the local store.
public enum SyncApplyOutcome: Equatable, Sendable {
  /// Applied, and everything it refers to was found.
  case applied
  /// Applied, but it refers to records this device hasn't received yet (a citation's
  /// bibliography entry, for example). `SyncRecordType.resolveLinks` is retried on
  /// later syncs until they arrive.
  case appliedWithMissingLinks
  /// Not applied, because the record it belongs to (a paper page's note, for example)
  /// hasn't arrived yet. It's tried again on the next sync.
  case deferred
  /// Nothing to apply locally, e.g. a paper page whose note was deleted.
  case skipped
}

/// What a record type can use while applying a payload.
@MainActor
public struct SyncApplyContext {
  public let modelContext: ModelContext
  /// Whether the cloud has marked this record id deleted.
  let cloudHasDeleted: (_ recordID: String) -> Bool

  /// Whether a record of `type` with `id` that isn't in the local store yet may still
  /// arrive. CloudKit delivers records in no particular order, so a record this device
  /// hasn't seen at all may simply not have arrived yet; only a deletion settles it.
  public func willArrive<T: SyncRecordType>(_ type: T.Type, id: String) -> Bool {
    !cloudHasDeleted(CKModels.recordID(type: T.typeName, id: id))
  }
}

/// The data a synced record carries.
public protocol SyncPayload: Codable, Equatable {
  /// When the model was last changed, on the device that changed it, in seconds since
  /// 1970 (`SyncCoding.time`). Decides which side wins a conflict.
  var utime: Double { get }
}

/// A kind of local model that syncs through CloudKit.
///
/// A conformance describes how to find the models, how to turn one into a `Payload`
/// (the plain data that travels), and how to apply a payload back onto the local store.
/// Fields that can be rebuilt on each device (parsed HTML, a table of contents, plain
/// text for search) are left out of payloads.
@MainActor
public protocol SyncRecordType {
  /// The local model, or a small wrapper when a model needs context to be synced
  /// (a paper page and the note it belongs to, for example).
  associatedtype Model
  /// The synced data. Must encode deterministically: sort any collections whose order
  /// isn't meaningful.
  associatedtype Payload: SyncPayload

  /// The record type stored in `CKModelRecord.modelType`. Never change it once shipped.
  static var typeName: String { get }

  static func allModels(in context: ModelContext) throws -> [Model]
  static func model(withID id: String, in context: ModelContext) throws -> Model?
  static func id(of model: Model) -> String
  static func payload(of model: Model) -> Payload

  /// When the model last changed on this device. Decides which side wins a conflict.
  static func modifiedAt(of model: Model) -> Date

  /// Changes whenever the payload would. Defaults to the hash of the encoded payload;
  /// types holding large blobs may hash something cheaper.
  static func fingerprint(of model: Model) throws -> String

  static func insert(_ payload: Payload, in sync: SyncApplyContext) throws -> SyncApplyOutcome
  static func update(_ model: Model, with payload: Payload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  static func delete(_ model: Model, in context: ModelContext)

  /// Links references that were missing when the payload was applied. Returns true once
  /// nothing is left waiting.
  static func resolveLinks(of model: Model, from payload: Payload, in sync: SyncApplyContext)
    throws -> Bool

  /// Called when both devices changed a record and the remote version wins, before the
  /// remote payload is applied. Override to keep the local version somewhere.
  static func keepLosingLocalVersion(of model: Model, against payload: Payload, in context: ModelContext)
    throws
  /// Called when both devices changed a record and the local version wins. Override to
  /// keep the remote version somewhere.
  static func keepLosingRemoteVersion(_ payload: Payload, against model: Model, in context: ModelContext)
    throws
}

@MainActor
extension SyncRecordType {
  public static func fingerprint(of model: Model) throws -> String {
    try SyncCoding.fingerprint(payload(of: model))
  }

  public static func resolveLinks(
    of model: Model, from payload: Payload, in sync: SyncApplyContext
  ) throws -> Bool {
    true
  }

  public static func keepLosingLocalVersion(
    of model: Model, against payload: Payload, in context: ModelContext
  ) throws {}

  public static func keepLosingRemoteVersion(
    _ payload: Payload, against model: Model, in context: ModelContext
  ) throws {}
}
