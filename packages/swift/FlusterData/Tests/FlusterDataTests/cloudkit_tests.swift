//
//  cloudkit_tests.swift
//  FlusterDataTests
//
//  The CloudKit envelope store (`CKModels`): one row per record, writes that only
//  move time forward, and tombstones.
//

import Foundation
import SwiftData
import Testing

@testable import FlusterData

@MainActor
@Suite("CloudKit envelope store")
struct CloudKitTests {
  private let store: TestStore

  init() throws {
    store = try TestStore.cloudKitInMemory()
  }

  private func write(
    _ recordID: String, payload: String, deleted: Bool = false, at time: Double
  ) throws -> CKModelRecord {
    let date = Date(timeIntervalSince1970: time)
    return try CKModels.write(
      recordID: recordID, modelType: "Note", payload: Data(payload.utf8),
      deletedAt: deleted ? date : nil, at: date, in: store.context)
  }

  @Test func recordIdsRoundTripEvenWhenTheModelIdHasAColon() {
    let recordID = CKModels.recordID(type: "Note", id: "seed:note/welcome")
    #expect(recordID == "Note:seed:note/welcome")
    #expect(CKModels.modelID(fromRecordID: recordID) == "seed:note/welcome")
  }

  @Test func writeInsertsThenUpdatesInPlace() throws {
    _ = try write("Note:a", payload: "1", at: 1_000)
    _ = try write("Note:a", payload: "2", at: 2_000)
    try store.context.save()
    let rows = try store.all(CKModelRecord.self)
    #expect(rows.count == 1)
    #expect(rows.first?.payload == Data("2".utf8))
    #expect(rows.first?.updatedAt == Date(timeIntervalSince1970: 2_000))
  }

  @Test func writesRecordWhatTheyBuildOn() throws {
    let date = Date(timeIntervalSince1970: 1_000)
    let first = try CKModels.write(
      recordID: "Note:a", modelType: "Note", payload: Data("1".utf8), deletedAt: nil, basedOn: 500,
      at: date, in: store.context)
    #expect(first.basedOn == 500)
    let second = try CKModels.write(
      recordID: "Note:a", modelType: "Note", payload: Data("2".utf8), deletedAt: nil,
      at: date.addingTimeInterval(1), in: store.context)
    #expect(second.basedOn == nil)
  }

  @Test func anUnchangedWriteTouchesNothing() throws {
    let first = try write("Note:a", payload: "same", at: 1_000)
    try store.context.save()
    let second = try write("Note:a", payload: "same", at: 5_000)
    #expect(second.updatedAt == Date(timeIntervalSince1970: 1_000))
    #expect(store.context.hasChanges == false)
    #expect(first === second)
  }

  @Test func updatedAtMovesForwardEvenWhenTheWritersClockIsBehind() throws {
    _ = try write("Note:a", payload: "from a fast clock", at: 9_000)
    let written = try write("Note:a", payload: "from a slow clock", at: 1_000)
    #expect(written.payload == Data("from a slow clock".utf8))
    #expect(written.updatedAt > Date(timeIntervalSince1970: 9_000))
  }

  @Test func tombstonesKeepTheRecordAndEmptyThePayload() throws {
    _ = try write("Note:a", payload: "body", at: 1_000)
    let tombstone = try write("Note:a", payload: "", deleted: true, at: 2_000)
    try store.context.save()
    #expect(tombstone.isTombstone)
    #expect(tombstone.payload.isEmpty)
    #expect(try store.count(CKModelRecord.self) == 1)

    let revived = try write("Note:a", payload: "back", at: 3_000)
    #expect(revived.isTombstone == false)
  }

  @Test func latestRecordsCollapsesDuplicatesToTheNewest() throws {
    // CloudKit-backed stores can't enforce uniqueness: two devices that created the same
    // record offline leave two rows after they sync.
    for (payload, time) in [("old", 1_000.0), ("newest", 3_000), ("middle", 2_000)] {
      store.context.insert(
        CKModelRecord(
          recordID: "Note:a", modelType: "Note", payload: Data(payload.utf8),
          updatedAt: Date(timeIntervalSince1970: time)))
    }
    store.context.insert(
      CKModelRecord(recordID: "Note:b", modelType: "Note", payload: Data("b".utf8)))
    store.context.insert(
      CKModelRecord(recordID: "Paper:p", modelType: "Paper", payload: Data("p".utf8)))
    try store.context.save()

    let latest = try CKModels.latestRecords(ofType: "Note", in: store.context)
    #expect(latest.count == 2)
    #expect(latest.first(where: { $0.recordID == "Note:a" })?.payload == Data("newest".utf8))
    try store.context.save()
    #expect(try store.all(CKModelRecord.self).filter { $0.recordID == "Note:a" }.count == 1)
  }

  @Test func writeAlsoCollapsesDuplicates() throws {
    for time in [1_000.0, 2_000] {
      store.context.insert(
        CKModelRecord(
          recordID: "Note:a", modelType: "Note", payload: Data("\(time)".utf8),
          updatedAt: Date(timeIntervalSince1970: time)))
    }
    try store.context.save()
    _ = try write("Note:a", payload: "new", at: 3_000)
    try store.context.save()
    #expect(try store.count(CKModelRecord.self) == 1)
  }

  @Test func latestRecordFindsTheNewestRow() throws {
    _ = try write("Note:a", payload: "1", at: 1_000)
    try store.context.save()
    #expect(try CKModels.latestRecord("Note:a", in: store.context)?.payload == Data("1".utf8))
    #expect(try CKModels.latestRecord("Note:missing", in: store.context) == nil)
  }

  @Test func deleteRemovesEveryRowForARecord() throws {
    for _ in 0..<2 {
      store.context.insert(CKModelRecord(recordID: "Note:x", modelType: "Note", payload: Data()))
    }
    store.context.insert(CKModelRecord(recordID: "Note:y", modelType: "Note", payload: Data()))
    try store.context.save()

    try CKModels.delete(recordID: "Note:x", in: store.context)
    try store.context.save()
    #expect(try store.all(CKModelRecord.self).map(\.recordID) == ["Note:y"])
  }
}
