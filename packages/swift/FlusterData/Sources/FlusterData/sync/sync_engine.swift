//
//  sync_engine.swift
//  FlusterData
//
//  Moves changes between the local store and the CloudKit envelope store. See
//  README.md in this folder for the design.
//

import Foundation
import OSLog
import SwiftData

/// Syncs the local store with the CloudKit envelope store, one pass at a time.
///
/// A pass first imports (applies records other devices changed), then exports (writes
/// records this device changed). CloudKit itself moves the envelope store's rows
/// between devices; the engine never talks to the network.
///
/// The engine needs no locking: everything runs on the main actor, on the same
/// `ModelContext` the UI uses, so changes appear in the UI as soon as they're applied.
@MainActor
public final class SyncEngine {
  /// What one pass did.
  public struct Report: Equatable, Sendable, CustomStringConvertible {
    /// Records another device created or changed, applied here.
    public var applied = 0
    /// Records another device deleted, deleted here.
    public var deletedLocally = 0
    /// Records changed here, written to the cloud.
    public var exported = 0
    /// Records deleted here, marked deleted in the cloud.
    public var tombstoned = 0
    /// Records both devices changed. The losing note text is kept as a copy.
    public var conflicts = 0
    /// Records waiting for the record they belong to.
    public var deferred = 0
    /// Records that couldn't be read (e.g. written by a newer app version).
    public var failed = 0
    /// Deletions refused by the mass-deletion safety check.
    public var blockedDeletions = 0

    public init() {}

    public var isEmpty: Bool { self == Report() }

    public var description: String {
      "applied \(applied), deleted locally \(deletedLocally), exported \(exported), "
        + "tombstoned \(tombstoned), conflicts \(conflicts), deferred \(deferred), "
        + "failed \(failed), blocked deletions \(blockedDeletions)"
    }
  }

  /// A batch of deletions of one record type is refused when it's larger than this and
  /// larger than `massDeletionFraction` of that type's synced records. It guards against
  /// a replaced or damaged store (or a bug) deleting everything everywhere. The records
  /// stay as they are and are reconsidered on later syncs.
  public static let massDeletionMinimum = 25
  public static let massDeletionFraction = 0.5

  private let local: ModelContext
  private let cloud: ModelContext
  private let stateStore: SyncStateStore
  private let localStoreIdentity: String
  private let now: () -> Date
  private let logger = Logger(subsystem: "com.flusterapp.fluster", category: "Sync")

  /// - Parameters:
  ///   - local: The app's local store, normally the main context the UI uses.
  ///   - cloud: The CloudKit envelope store (`CKModels.makeContainer()`).
  ///   - stateStore: Where this device keeps its `SyncState`.
  ///   - localStoreIdentity: Identifies the local store; see `SyncState.localStoreIdentity`.
  ///   - now: The clock. Tests pass their own.
  public init(
    local: ModelContext, cloud: ModelContext, stateStore: SyncStateStore,
    localStoreIdentity: String, now: @escaping () -> Date = Date.init
  ) {
    self.local = local
    self.cloud = cloud
    self.stateStore = stateStore
    self.localStoreIdentity = localStoreIdentity
    self.now = now
  }

  /// Runs one pass. Safe to call at any time and as often as needed: a pass with
  /// nothing to do changes nothing.
  @discardableResult
  public func sync() throws -> Report {
    var state = loadState()
    var report = Report()
    do {
      // Import in dependency order, so references usually resolve in the same pass:
      // PDFs before the bibliography entries that attach them, entries before the notes
      // that cite them, notes before their paper pages, PDFs before their pages' markup.
      try importRecords(PdfSync.self, &state, &report)
      try importRecords(PdfMarkupSync.self, &state, &report)
      try importRecords(AudioRecordingSync.self, &state, &report)
      try importRecords(ImageSync.self, &state, &report)
      try importRecords(BibEntrySync.self, &state, &report)
      try importRecords(NoteSync.self, &state, &report)
      try importRecords(PaperSync.self, &state, &report)
      try resolvePendingLinks(&state)

      try exportRecords(PdfSync.self, &state, &report)
      try exportRecords(PdfMarkupSync.self, &state, &report)
      try exportRecords(AudioRecordingSync.self, &state, &report)
      try exportRecords(ImageSync.self, &state, &report)
      try exportRecords(BibEntrySync.self, &state, &report)
      try exportRecords(NoteSync.self, &state, &report)
      try exportRecords(PaperSync.self, &state, &report)
    } catch {
      // Every record's state entry is updated right after that record is handled, so
      // what was done so far is consistent: keep it rather than redo it next time.
      try? persist(state)
      throw error
    }
    try persist(state)
    if !report.isEmpty {
      logger.info("Sync: \(report.description, privacy: .public)")
    }
    return report
  }

  // MARK: - State

  private func loadState() -> SyncState {
    if let saved = stateStore.load(), saved.version == SyncState.currentVersion,
      saved.localStoreIdentity == localStoreIdentity
    {
      return saved
    }
    // No state, an old format, or a different local store: start over. Every record is
    // then compared afresh, and nothing is treated as deleted.
    return SyncState(localStoreIdentity: localStoreIdentity)
  }

  private func persist(_ state: SyncState) throws {
    // The data first: if the app stops in between, the next pass redoes some work
    // rather than skipping it.
    if local.hasChanges { try local.save() }
    if cloud.hasChanges { try cloud.save() }
    try stateStore.save(state)
  }

  /// The current time, on the millisecond grid used throughout (see `SyncCoding.time`).
  private func stamp() -> Date {
    SyncCoding.date(SyncCoding.time(now()))
  }

  private var applyContext: SyncApplyContext {
    SyncApplyContext(modelContext: local) { [cloud] recordID in
      guard let record = try? CKModels.latestRecord(recordID, in: cloud) else { return false }
      return record.isTombstone
    }
  }

  private func isMassDeletion(count: Int, ofSynced synced: Int) -> Bool {
    count > max(Self.massDeletionMinimum, Int(Double(synced) * Self.massDeletionFraction))
  }

  private func syncedCount(ofType typeName: String, in state: SyncState) -> Int {
    let prefix = typeName + ":"
    return state.records.keys.filter { $0.hasPrefix(prefix) }.count
  }

  // MARK: - Import

  private func importRecords<T: SyncRecordType>(
    _ type: T.Type, _ state: inout SyncState, _ report: inout Report
  ) throws {
    // Deletions are collected and applied at the end, so the safety check sees them all.
    var deletions: [(recordID: String, stamp: Double, model: T.Model)] = []

    for envelope in try CKModels.latestRecords(ofType: T.typeName, in: cloud) {
      let recordID = envelope.recordID
      let base = state.records[recordID]
      let stamp = SyncCoding.time(envelope.updatedAt)
      if let base, base.remoteUpdatedAt == stamp, base.remoteDeleted == envelope.isTombstone {
        continue  // Nothing new from other devices.
      }
      let id = CKModels.modelID(fromRecordID: recordID)
      let model = try T.model(withID: id, in: local)
      // This device's last write was replaced by one from a device that never saw it:
      // both wrote at about the same time. Whatever was written here hasn't reached
      // anyone else, so it counts as a local change even though nothing changed since.
      let replacesUnseenWrite = base.map { $0.writtenHere && envelope.basedOn != $0.remoteUpdatedAt } ?? false

      if envelope.isTombstone {
        guard let model else {
          state.records[recordID] = SyncState.Entry(
            remoteUpdatedAt: stamp, remoteDeleted: true, localFingerprint: nil)
          continue
        }
        if !replacesUnseenWrite, let known = base?.localFingerprint, try T.fingerprint(of: model) == known {
          deletions.append((recordID, stamp, model))
        } else {
          // Changed here (or never synced), so an edit beats a deletion. Keep it; a nil
          // fingerprint makes the export pass write it back to the cloud.
          state.records[recordID] = SyncState.Entry(
            remoteUpdatedAt: stamp, remoteDeleted: true, localFingerprint: nil)
        }
        continue
      }

      let payload: T.Payload
      do {
        payload = try SyncCoding.decode(T.Payload.self, from: envelope.payload)
      } catch {
        // Unreadable, most likely written by a newer version of the app. Leave the
        // local model alone and don't try again until the record changes.
        logger.error("Sync: can't read \(recordID, privacy: .public): \(error.localizedDescription, privacy: .public)")
        report.failed += 1
        state.records[recordID] = SyncState.Entry(
          remoteUpdatedAt: stamp, remoteDeleted: false, localFingerprint: base?.localFingerprint)
        continue
      }

      guard let model else {
        // New here, or deleted here while another device edited it (an edit beats a
        // deletion).
        let outcome = try T.insert(payload, in: applyContext)
        if outcome == .deferred {
          report.deferred += 1  // No state entry, so it's tried again next pass.
          continue
        }
        let inserted = try T.model(withID: id, in: local)
        try record(outcome, for: recordID, stamp: stamp, model: inserted, T.self, &state)
        if outcome != .skipped { report.applied += 1 }
        continue
      }

      let changedHere: Bool
      if replacesUnseenWrite {
        // Nothing is lost if both devices wrote the same thing.
        changedHere = T.payload(of: model) != payload
      } else if let known = base?.localFingerprint {
        changedHere = try T.fingerprint(of: model) != known
      } else {
        // Never compared with the cloud before: only an actual difference counts.
        changedHere = T.payload(of: model) != payload
      }

      if !changedHere {
        let outcome = try T.update(model, with: payload, in: applyContext)
        try record(outcome, for: recordID, stamp: stamp, model: model, T.self, &state)
        report.applied += 1
      } else if try remoteWins(payload, over: model, T.self) {
        // Both sides changed and the other device's change is newer.
        try T.keepLosingLocalVersion(of: model, against: payload, in: local)
        let outcome = try T.update(model, with: payload, in: applyContext)
        try record(outcome, for: recordID, stamp: stamp, model: model, T.self, &state)
        report.conflicts += 1
      } else {
        // Both sides changed and this device's change is newer. Keep it; a nil fingerprint
        // makes the export pass write it to the cloud, building on the version it beat.
        try T.keepLosingRemoteVersion(payload, against: model, in: local)
        state.records[recordID] = SyncState.Entry(
          remoteUpdatedAt: stamp, remoteDeleted: false, localFingerprint: nil)
        report.conflicts += 1
      }
    }

    guard !deletions.isEmpty else { return }
    if isMassDeletion(count: deletions.count, ofSynced: syncedCount(ofType: T.typeName, in: state)) {
      logger.error(
        "Sync: refused to delete \(deletions.count) \(T.typeName, privacy: .public) records another device deleted")
      report.blockedDeletions += deletions.count
      return
    }
    for deletion in deletions {
      T.delete(deletion.model, in: local)
      state.records[deletion.recordID] = SyncState.Entry(
        remoteUpdatedAt: deletion.stamp, remoteDeleted: true, localFingerprint: nil)
      state.pendingLinks.remove(deletion.recordID)
      report.deletedLocally += 1
    }
  }

  /// Whether the other device's version wins a conflict: the one edited last, judged by
  /// when each was edited (not when it was synced). An exact tie goes to the larger
  /// fingerprint, so both devices pick the same winner.
  private func remoteWins<T: SyncRecordType>(_ payload: T.Payload, over model: T.Model, _ type: T.Type)
    throws -> Bool
  {
    let remoteTime = payload.utime
    let localTime = SyncCoding.time(T.modifiedAt(of: model))
    if remoteTime != localTime { return remoteTime > localTime }
    return try SyncCoding.fingerprint(payload) > SyncCoding.fingerprint(T.payload(of: model))
  }

  /// Records that a remote record was applied.
  private func record<T: SyncRecordType>(
    _ outcome: SyncApplyOutcome, for recordID: String, stamp: Double, model: T.Model?,
    _ type: T.Type, _ state: inout SyncState
  ) throws {
    // The fingerprint after applying: what this device now agrees with the cloud on.
    // nil when the record has no local model of its own (see `SyncState.Entry`).
    let fingerprint = try model.map { try T.fingerprint(of: $0) }
    state.records[recordID] = SyncState.Entry(
      remoteUpdatedAt: stamp, remoteDeleted: false, localFingerprint: fingerprint)
    if outcome == .appliedWithMissingLinks {
      state.pendingLinks.insert(recordID)
    } else {
      state.pendingLinks.remove(recordID)
    }
  }

  // MARK: - Links

  private func resolvePendingLinks(_ state: inout SyncState) throws {
    for recordID in state.pendingLinks.sorted() {
      guard let envelope = try CKModels.latestRecord(recordID, in: cloud), !envelope.isTombstone
      else {
        state.pendingLinks.remove(recordID)
        continue
      }
      let resolved: Bool
      switch envelope.modelType {
        case NoteSync.typeName: resolved = try resolveLinks(NoteSync.self, envelope, &state)
        case BibEntrySync.typeName: resolved = try resolveLinks(BibEntrySync.self, envelope, &state)
        default: resolved = true
      }
      if resolved { state.pendingLinks.remove(recordID) }
    }
  }

  private func resolveLinks<T: SyncRecordType>(
    _ type: T.Type, _ envelope: CKModelRecord, _ state: inout SyncState
  ) throws -> Bool {
    let id = CKModels.modelID(fromRecordID: envelope.recordID)
    guard let payload = try? SyncCoding.decode(T.Payload.self, from: envelope.payload),
      let model = try T.model(withID: id, in: local)
    else { return true }
    let before = try T.fingerprint(of: model)
    let resolved = try T.resolveLinks(of: model, from: payload, in: applyContext)
    // Links that arrived from the cloud aren't a local edit. Unless the model was also
    // edited here, record them as agreed so they aren't exported straight back.
    if var entry = state.records[envelope.recordID], entry.localFingerprint == before {
      entry.localFingerprint = try T.fingerprint(of: model)
      state.records[envelope.recordID] = entry
    }
    return resolved
  }

  // MARK: - Export

  private func exportRecords<T: SyncRecordType>(
    _ type: T.Type, _ state: inout SyncState, _ report: inout Report
  ) throws {
    var present = Set<String>()
    for model in try T.allModels(in: local) {
      let recordID = CKModels.recordID(type: T.typeName, id: T.id(of: model))
      present.insert(recordID)
      let fingerprint = try T.fingerprint(of: model)
      let base = state.records[recordID]
      if base?.localFingerprint == fingerprint {
        continue  // Unchanged since it last matched the cloud.
      }
      let basedOn = base?.lineageForNextWrite
      let written = try CKModels.write(
        recordID: recordID, modelType: T.typeName, payload: try SyncCoding.encode(T.payload(of: model)),
        deletedAt: nil, basedOn: basedOn, at: stamp(), in: cloud)
      state.records[recordID] = SyncState.Entry(
        remoteUpdatedAt: SyncCoding.time(written.updatedAt), remoteDeleted: false,
        localFingerprint: fingerprint, writtenHere: true, basedOn: basedOn)
      report.exported += 1
    }

    // Records that had a local model the last time they synced, and no longer do, were
    // deleted here.
    let prefix = T.typeName + ":"
    let deleted = state.records
      .filter { $0.key.hasPrefix(prefix) && !present.contains($0.key) && $0.value.localFingerprint != nil }
      .map { $0.key }
      .sorted()
    guard !deleted.isEmpty else { return }
    if isMassDeletion(count: deleted.count, ofSynced: syncedCount(ofType: T.typeName, in: state)) {
      logger.error("Sync: refused to delete \(deleted.count) \(T.typeName, privacy: .public) records in the cloud")
      report.blockedDeletions += deleted.count
      return
    }
    for recordID in deleted {
      let time = stamp()
      let basedOn = state.records[recordID]?.lineageForNextWrite
      let written = try CKModels.write(
        recordID: recordID, modelType: T.typeName, payload: Data(), deletedAt: time,
        basedOn: basedOn, at: time, in: cloud)
      state.records[recordID] = SyncState.Entry(
        remoteUpdatedAt: SyncCoding.time(written.updatedAt), remoteDeleted: true,
        localFingerprint: nil, writtenHere: true, basedOn: basedOn)
      state.pendingLinks.remove(recordID)
      report.tombstoned += 1
    }
  }
}
