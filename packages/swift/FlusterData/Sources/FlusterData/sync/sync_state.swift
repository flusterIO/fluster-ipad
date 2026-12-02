//
//  sync_state.swift
//  FlusterData
//
//  What this device last agreed with the cloud, per record. Comparing against it is how
//  the engine tells "I changed this" apart from "another device changed this".
//

import Foundation

public struct SyncState: Codable, Equatable {
  /// Bump to make every device start over (re-compare everything) after an update.
  public static let currentVersion = 1

  public struct Entry: Codable, Equatable {
    /// The cloud record's `updatedAt` when this device last read or wrote it, in seconds
    /// since 1970. A different value means another device has written since.
    public var remoteUpdatedAt: Double
    /// Whether that cloud record was a tombstone.
    public var remoteDeleted: Bool
    /// The local model's fingerprint when it last matched the cloud. nil when there is no
    /// local model for the record: it was deleted here, or the record maps onto a
    /// differently identified local model (see `BibEntrySync.insert`).
    public var localFingerprint: String?
    /// Whether this device wrote the cloud record at `remoteUpdatedAt`.
    public var writtenHere: Bool
    /// For a record written here: its `CKModelRecord.basedOn`.
    public var basedOn: Double?

    public init(
      remoteUpdatedAt: Double, remoteDeleted: Bool, localFingerprint: String?,
      writtenHere: Bool = false, basedOn: Double? = nil
    ) {
      self.remoteUpdatedAt = remoteUpdatedAt
      self.remoteDeleted = remoteDeleted
      self.localFingerprint = localFingerprint
      self.writtenHere = writtenHere
      self.basedOn = basedOn
    }

    /// The `basedOn` for this device's next write of the record: the newest version from
    /// another device it builds on. Successive writes from one device keep pointing at
    /// the same foreign version, so a device that missed some of them in between (CloudKit
    /// only delivers the latest) still recognizes the newest as building on its own.
    public var lineageForNextWrite: Double? {
      writtenHere ? basedOn : remoteUpdatedAt
    }
  }

  public var version: Int = SyncState.currentVersion
  /// Identifies the local store this state describes. If the store is replaced (deleted,
  /// reset, restored) the state no longer describes it and is discarded; otherwise the
  /// replaced store's missing models would look like deletions and wipe the cloud.
  public var localStoreIdentity: String?
  /// Keyed by `CKModelRecord.recordID`.
  public var records: [String: Entry] = [:]
  /// Record ids applied with references that hadn't arrived yet (see
  /// `SyncApplyOutcome.appliedWithMissingLinks`).
  public var pendingLinks: Set<String> = []

  public init(localStoreIdentity: String? = nil) {
    self.localStoreIdentity = localStoreIdentity
  }
}

/// Where a device keeps its `SyncState`.
public protocol SyncStateStore: AnyObject {
  /// The saved state, or nil when there is none (or it can't be read).
  func load() -> SyncState?
  func save(_ state: SyncState) throws
}

/// Keeps the state in a JSON file in Application Support. It lives beside the local
/// store, so deleting the app removes both.
public final class FileSyncStateStore: SyncStateStore {
  public let url: URL

  public init(url: URL) {
    self.url = url
  }

  /// `Application Support/FlusterSync/sync-state.json` in the app's container.
  public static func defaultURL() throws -> URL {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return support.appendingPathComponent("FlusterSync", isDirectory: true)
      .appendingPathComponent("sync-state.json")
  }

  public func load() -> SyncState? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(SyncState.self, from: data)
  }

  public func save(_ state: SyncState) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(state).write(to: url, options: .atomic)
  }
}

/// Keeps the state in memory. For tests.
public final class InMemorySyncStateStore: SyncStateStore {
  public var state: SyncState?

  public init(state: SyncState? = nil) {
    self.state = state
  }

  public func load() -> SyncState? { state }

  public func save(_ state: SyncState) throws {
    self.state = state
  }
}
