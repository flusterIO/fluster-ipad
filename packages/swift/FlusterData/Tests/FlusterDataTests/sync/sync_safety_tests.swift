//
//  sync_safety_tests.swift
//  FlusterDataTests
//
//  The guards that keep a bug, a replaced store or bad data from deleting notes on every
//  device, and the bookkeeping that lets sync resume correctly after a relaunch.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("Sync safety")
struct SyncSafetyTests {
  private let devices: TwoDevices
  private var mac: SyncDevice { devices.mac }
  private var ipad: SyncDevice { devices.ipad }

  init() throws {
    devices = try TwoDevices()
  }

  /// `count` notes, synced to both devices.
  @discardableResult
  private func syncedNotes(_ count: Int) throws -> [NoteModel] {
    let notes = try (0..<count).map { try mac.createNote(body: "note \($0)") }
    try devices.settle()
    #expect(try ipad.count(NoteModel.self) == count)
    return notes
  }

  // MARK: - Replaced or emptied stores

  /// Deleting the app's store (or restoring an old one) must not look like the user
  /// deleting every note.
  @Test func aReplacedLocalStoreRestoresFromTheCloudInsteadOfWipingIt() throws {
    let notes = try syncedNotes(40)
    for note in notes { mac.context.delete(note) }
    try mac.context.save()
    mac.restartEngine(localStoreIdentity: "a brand new store")

    let report = try mac.sync()
    #expect(report.tombstoned == 0)
    #expect(report.applied == 40)
    #expect(try mac.count(NoteModel.self) == 40)

    try devices.settle()
    #expect(try ipad.count(NoteModel.self) == 40)
  }

  @Test func emptyingTheStoreIsRefusedAsAMassDeletion() throws {
    let notes = try syncedNotes(40)
    for note in notes { mac.context.delete(note) }

    let report = try mac.sync()
    #expect(report.tombstoned == 0)
    #expect(report.blockedDeletions == 40)

    try FakeCloud.deliver(from: mac, to: ipad)
    try ipad.sync()
    #expect(try ipad.count(NoteModel.self) == 40)
  }

  @Test func aSmallBatchOfDeletionsGoesThrough() throws {
    let notes = try syncedNotes(40)
    for note in notes.prefix(10) { mac.context.delete(note) }

    let report = try mac.sync()
    #expect(report.tombstoned == 10)
    #expect(report.blockedDeletions == 0)
    try devices.settle()
    #expect(try ipad.count(NoteModel.self) == 30)
  }

  /// Under the minimum, even deleting everything is allowed: someone with a handful of
  /// notes can clear them out.
  @Test func deletingEverythingIsAllowedForAFewNotes() throws {
    let notes = try syncedNotes(SyncEngine.massDeletionMinimum)
    for note in notes { mac.context.delete(note) }
    #expect(try mac.sync().tombstoned == SyncEngine.massDeletionMinimum)
    try devices.settle()
    #expect(try ipad.count(NoteModel.self) == 0)
  }

  /// The same check on the receiving side: tombstones for most of the library, however
  /// they got into the cloud, are refused.
  @Test func massTombstonesFromTheCloudAreRefused() throws {
    let notes = try syncedNotes(40)
    for note in notes {
      try CKModels.write(
        recordID: CKModels.recordID(type: NoteSync.typeName, id: note.id), modelType: NoteSync.typeName,
        payload: Data(), deletedAt: ipad.clock.now, at: ipad.clock.now.addingTimeInterval(60),
        in: ipad.cloud.context)
    }

    let report = try ipad.sync()
    #expect(report.blockedDeletions == 40)
    #expect(report.deletedLocally == 0)
    #expect(try ipad.count(NoteModel.self) == 40)
  }

  // MARK: - Bad or unexpected cloud data

  /// A record this version can't read (most likely from a newer app version) is skipped
  /// without stopping the rest of the sync, and isn't retried until it changes.
  @Test func anUnreadableRecordIsSkipped() throws {
    ipad.cloud.context.insert(
      CKModelRecord(
        recordID: CKModels.recordID(type: NoteSync.typeName, id: "from-the-future"),
        modelType: NoteSync.typeName, payload: Data("not json".utf8), updatedAt: ipad.clock.now))
    try ipad.cloud.context.save()
    let good = try mac.createNote(body: "readable")
    try mac.sync()
    try FakeCloud.deliver(from: mac, to: ipad)

    let report = try ipad.sync()
    #expect(report.failed == 1)
    #expect(report.applied == 1)
    #expect(try ipad.note(good.id) != nil)
    #expect(try ipad.note("from-the-future") == nil)

    let again = try ipad.sync()
    #expect(again.failed == 0)
    #expect(again.tombstoned == 0)
  }

  /// Record types a newer app version adds are left alone by this one.
  @Test func unknownRecordTypesAreIgnored() throws {
    ipad.cloud.context.insert(
      CKModelRecord(
        recordID: "Flashcard:1", modelType: "Flashcard", payload: Data("{}".utf8),
        updatedAt: ipad.clock.now))
    try ipad.cloud.context.save()

    #expect(try ipad.sync().isEmpty)
    #expect(try ipad.cloud.count(CKModelRecord.self) == 1)
  }

  /// CloudKit can't enforce uniqueness, so two rows for one record can arrive. The newest
  /// one counts and the rest are removed.
  @Test func duplicateCloudRowsCollapseToTheNewest() throws {
    let note = try syncedNotes(1)[0]
    let recordID = CKModels.recordID(type: NoteSync.typeName, id: note.id)
    var payload = NoteSync.payload(of: note)
    payload.body = "the newest row"
    payload.utime = SyncCoding.time(ipad.clock.now.addingTimeInterval(120))
    ipad.cloud.context.insert(
      CKModelRecord(
        recordID: recordID, modelType: NoteSync.typeName, payload: try SyncCoding.encode(payload),
        updatedAt: ipad.clock.now.addingTimeInterval(120)))
    try ipad.cloud.context.save()
    #expect(try ipad.cloud.all(CKModelRecord.self).filter { $0.recordID == recordID }.count == 2)

    try ipad.sync()
    #expect(try ipad.note(note.id)?.markdown.body == "the newest row")
    #expect(try ipad.cloud.all(CKModelRecord.self).filter { $0.recordID == recordID }.count == 1)
  }

  // MARK: - Sync state

  @Test func syncStateSurvivesARelaunch() throws {
    let note = try syncedNotes(1)[0]
    mac.restartEngine()
    #expect(try mac.sync().isEmpty)

    try mac.delete(note)
    #expect(try mac.sync().tombstoned == 1)
  }

  /// If the state is from an older format it's discarded, and everything is compared
  /// afresh: nothing is treated as deleted.
  @Test func anOutdatedStateStartsOverSafely() throws {
    let note = try syncedNotes(1)[0]
    var state = try #require(mac.stateStore.state)
    state.version = SyncState.currentVersion - 1
    mac.stateStore.state = state

    try mac.delete(note)
    let report = try mac.sync()
    #expect(report.tombstoned == 0)
    // With no state, the cloud's copy is simply a note this device doesn't have yet.
    #expect(try mac.note(note.id) != nil)
  }

  @Test func theStateFileRoundTrips() throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("sync-state-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = FileSyncStateStore(url: folder.appendingPathComponent("sync-state.json"))
    #expect(store.load() == nil)

    var state = SyncState(localStoreIdentity: "store")
    state.records["Note:1"] = SyncState.Entry(
      remoteUpdatedAt: 1.5, remoteDeleted: false, localFingerprint: "abc", writtenHere: true, basedOn: 1.25)
    state.records["Note:2"] = SyncState.Entry(remoteUpdatedAt: 2, remoteDeleted: true, localFingerprint: nil)
    state.pendingLinks = ["Note:1"]
    try store.save(state)

    #expect(FileSyncStateStore(url: store.url).load() == state)
  }

  @Test func aDamagedStateFileStartsOver() throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("sync-state-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("sync-state.json")
    try Data("{ half a file".utf8).write(to: url)

    #expect(FileSyncStateStore(url: url).load() == nil)
  }
}
