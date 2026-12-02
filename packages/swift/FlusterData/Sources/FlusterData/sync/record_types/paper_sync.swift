//
//  paper_sync.swift
//  FlusterData
//
//  Syncs a note's paper pages (the iPad's Paper tab), one record per page.
//

import Foundation
import SwiftData

public struct PaperPayload: SyncPayload {
  public var id: String
  /// The note the page belongs to.
  public var noteID: String
  public var pageIndex: Int
  public var drawing: Data
  public var markup: Data
  public var ctime: Double
  public var utime: Double
}

/// A paper page together with its note. `PaperModel` has no reference back to its
/// note, and a page's record needs one.
public struct OwnedPaper {
  public let paper: PaperModel
  public let note: NoteModel
}

public enum PaperSync: SyncRecordType {
  public typealias Model = OwnedPaper
  public typealias Payload = PaperPayload

  public static let typeName = "Paper"

  public static func allModels(in context: ModelContext) throws -> [OwnedPaper] {
    try context.fetch(FetchDescriptor<NoteModel>()).flatMap { note in
      note.paper.map { OwnedPaper(paper: $0, note: note) }
    }
  }

  public static func model(withID id: String, in context: ModelContext) throws -> OwnedPaper? {
    for note in try context.fetch(FetchDescriptor<NoteModel>()) {
      if let paper = note.paper.first(where: { $0.id == id }) {
        return OwnedPaper(paper: paper, note: note)
      }
    }
    return nil
  }

  public static func id(of model: OwnedPaper) -> String { model.paper.id }

  public static func modifiedAt(of model: OwnedPaper) -> Date { model.paper.utime }

  public static func payload(of model: OwnedPaper) -> PaperPayload {
    PaperPayload(
      id: model.paper.id,
      noteID: model.note.id,
      pageIndex: model.paper.pageIndex,
      drawing: model.paper.drawing,
      markup: model.paper.markup,
      ctime: SyncCoding.time(model.paper.ctime),
      utime: SyncCoding.time(model.paper.utime))
  }

  /// Hashes the raw bytes rather than the JSON payload, which would base64 every
  /// drawing on every sync.
  public static func fingerprint(of model: OwnedPaper) throws -> String {
    let paper = model.paper
    let metadata = "\(model.note.id)|\(paper.pageIndex)|\(SyncCoding.time(paper.ctime))|\(SyncCoding.time(paper.utime))"
    return SyncCoding.sha256([Data(metadata.utf8), paper.drawing, paper.markup])
  }

  public static func insert(_ payload: PaperPayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    guard let note = try NoteSync.model(withID: payload.noteID, in: sync.modelContext) else {
      return sync.willArrive(NoteSync.self, id: payload.noteID) ? .deferred : .skipped
    }
    let paper = PaperModel(markup: payload.markup, drawing: payload.drawing, pageIndex: payload.pageIndex)
    paper.id = payload.id
    apply(payload, to: paper)
    sync.modelContext.insert(paper)
    note.paper.append(paper)
    return .applied
  }

  public static func update(_ model: OwnedPaper, with payload: PaperPayload, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    apply(payload, to: model.paper)
    return .applied
  }

  public static func delete(_ model: OwnedPaper, in context: ModelContext) {
    model.note.paper.removeAll { $0.id == model.paper.id }
    context.delete(model.paper)
  }

  private static func apply(_ payload: PaperPayload, to paper: PaperModel) {
    if paper.drawing != payload.drawing { paper.drawing = payload.drawing }
    if paper.markup != payload.markup { paper.markup = payload.markup }
    paper.pageIndex = payload.pageIndex
    paper.ctime = SyncCoding.date(payload.ctime)
    paper.utime = SyncCoding.date(payload.utime)
  }
}
