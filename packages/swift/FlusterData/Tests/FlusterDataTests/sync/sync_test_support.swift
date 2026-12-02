//
//  sync_test_support.swift
//  FlusterDataTests
//
//  A simulated pair of devices for testing sync without iCloud. Each device has its own
//  local store, its own copy of the CloudKit envelope store (as on a real device) and
//  its own clock. `FakeCloud` plays CloudKit, carrying records between the copies, and
//  can hold some back to reproduce records arriving out of order.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

/// A device's clock, which tests move by hand.
@MainActor
final class TestClock {
  var now: Date

  init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
    self.now = now
  }

  func advance(by seconds: TimeInterval = 1) {
    now = now.addingTimeInterval(seconds)
  }
}

/// One simulated device.
@MainActor
final class SyncDevice {
  let name: String
  let local: TestStore
  /// This device's copy of the CloudKit store.
  let cloud: TestStore
  let clock: TestClock
  let stateStore: InMemorySyncStateStore
  private(set) var engine: SyncEngine

  var context: ModelContext { local.context }

  init(name: String, clock: TestClock = TestClock()) throws {
    self.name = name
    self.local = try TestStore.inMemory()
    self.cloud = try TestStore.cloudKitInMemory()
    self.clock = clock
    self.stateStore = InMemorySyncStateStore()
    self.engine = SyncEngine(
      local: local.context, cloud: cloud.context, stateStore: stateStore,
      localStoreIdentity: "store-\(name)", now: { [clock] in clock.now })
  }

  @discardableResult
  func sync() throws -> SyncEngine.Report {
    try context.save()
    return try engine.sync()
  }

  /// Replaces the engine, e.g. to simulate the app relaunching or the store being swapped.
  func restartEngine(localStoreIdentity: String? = nil) {
    engine = SyncEngine(
      local: local.context, cloud: cloud.context, stateStore: stateStore,
      localStoreIdentity: localStoreIdentity ?? "store-\(name)", now: { [clock] in clock.now })
  }

  // MARK: - Making changes, as the app would

  /// Creates a note the way the app does, stamped with this device's clock.
  @discardableResult
  func createNote(id: String? = nil, body: String = "# A note") throws -> NoteModel {
    let note = NoteModel(id: id, markdown: MarkdownNote(body: body))
    note.ctime = clock.now
    note.utime = clock.now
    context.insert(note)
    try context.save()
    return note
  }

  /// Edits a note's text, stamping it as the editor does.
  func edit(_ note: NoteModel, body: String) throws {
    note.markdown.body = body
    note.utime = clock.now
    try context.save()
  }

  func delete(_ note: NoteModel) throws {
    context.delete(note)
    try context.save()
  }

  // MARK: - Reading

  func notes() throws -> [NoteModel] {
    try context.fetch(FetchDescriptor<NoteModel>(sortBy: [SortDescriptor(\.ctime)]))
  }

  func note(_ id: String) throws -> NoteModel? {
    try NoteSync.model(withID: id, in: context)
  }

  func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
    try local.count(type)
  }

  /// This device's copy of a cloud record.
  func cloudRecord(_ type: String, _ id: String) throws -> CKModelRecord? {
    try CKModels.latestRecord(CKModels.recordID(type: type, id: id), in: cloud.context)
  }
}

/// Plays CloudKit: carries records from one device's copy of the store to another's.
@MainActor
enum FakeCloud {
  /// Copies `source`'s records into `destination`'s copy. A record replaces the copy's
  /// version when it's newer, as the server's latest write would.
  /// - Parameter only: Deliver just the records this returns true for; the rest stay
  ///   behind, as records still in flight do.
  static func deliver(
    from source: SyncDevice, to destination: SyncDevice,
    only shouldDeliver: (CKModelRecord) -> Bool = { _ in true }
  ) throws {
    try source.cloud.context.save()
    let incoming = try source.cloud.all(CKModelRecord.self).filter(shouldDeliver)
    let existing = try destination.cloud.all(CKModelRecord.self)
    for record in incoming {
      if let current = existing.first(where: { $0.recordID == record.recordID }) {
        guard record.updatedAt > current.updatedAt else { continue }
        current.modelType = record.modelType
        current.payload = record.payload
        current.updatedAt = record.updatedAt
        current.deletedAt = record.deletedAt
        current.basedOn = record.basedOn
      } else {
        destination.cloud.context.insert(
          CKModelRecord(
            recordID: record.recordID, modelType: record.modelType, payload: record.payload,
            updatedAt: record.updatedAt, deletedAt: record.deletedAt, basedOn: record.basedOn))
      }
    }
    try destination.cloud.context.save()
  }

  /// Delivers in both directions.
  static func exchange(_ a: SyncDevice, _ b: SyncDevice) throws {
    try deliver(from: a, to: b)
    try deliver(from: b, to: a)
  }
}

/// A Mac and an iPad signed into the same iCloud account.
@MainActor
struct TwoDevices {
  let mac: SyncDevice
  let ipad: SyncDevice

  init() throws {
    mac = try SyncDevice(name: "mac")
    ipad = try SyncDevice(name: "ipad")
  }

  /// Syncs both devices, with CloudKit delivering in between, until neither has anything
  /// left to do. Fails the test if they don't settle, which would mean the devices keep
  /// sending each other changes.
  func settle(maxRounds: Int = 6, sourceLocation: SourceLocation = #_sourceLocation) throws {
    for _ in 0..<maxRounds {
      let macReport = try mac.sync()
      try FakeCloud.deliver(from: mac, to: ipad)
      let ipadReport = try ipad.sync()
      try FakeCloud.deliver(from: ipad, to: mac)
      if macReport.isEmpty && ipadReport.isEmpty { return }
    }
    Issue.record("The devices never settled", sourceLocation: sourceLocation)
  }

  /// Both devices' clocks move forward together.
  func advanceClocks(by seconds: TimeInterval = 1) {
    mac.clock.advance(by: seconds)
    ipad.clock.advance(by: seconds)
  }
}
