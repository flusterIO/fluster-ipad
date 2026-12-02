//
//  note_sync.swift
//  FlusterData
//
//  Syncs notes: their text and everything the user sets on them. Paper pages sync
//  separately (`PaperSync`), so typing in a note never re-uploads its drawings.
//

import Foundation
import SwiftData

/// The synced part of a `NoteModel`.
///
/// Left out, because each device rebuilds them when the note is parsed: the parsed
/// HTML, plain text and table of contents, equations, dictionary entries and the
/// 3-d vector. `lastRead` is per device. The front matter's `fsPath` belongs to the
/// Mac's notes folder, so it stays on the Mac.
public struct NotePayload: SyncPayload {
  public var id: String
  public var body: String
  /// The title parsed from the body, so lists show it before the note is parsed here.
  public var title: String?
  public var ctime: Double
  public var utime: Double
  public var bookmarked: Bool
  public var protected: Bool
  public var subject: String?
  public var topic: String?
  /// Tag names, sorted.
  public var tags: [String]
  /// Linked bibliography entries, sorted by id.
  public var citations: [CitationLink]
  /// `NoteModel.bibEntryStrategyMap`, with the strategies as raw values.
  public var citationStrategies: [String: String]
  public var frontMatter: FrontMatterPayload

  public struct CitationLink: Codable, Equatable {
    public var bibEntryID: String
    /// Lets a device that has the same entry under another id link it anyway.
    public var citationKey: String?
  }

  public struct FrontMatterPayload: Codable, Equatable {
    public var title: String?
    public var userDefinedId: String?
    public var ignoreParsers: [String]
    public var summary: SummaryPayload?
  }

  public struct SummaryPayload: Codable, Equatable {
    /// A `NoteSummaryGenerationMethod` raw value.
    public var generationMethod: String
    public var body: String
    public var ctime: Double
    public var valid: Bool
  }
}

public enum NoteSync: SyncRecordType {
  public typealias Model = NoteModel
  public typealias Payload = NotePayload

  public static let typeName = "Note"
  /// Added to the copy kept when two devices edited the same note's text at once.
  public static let conflictTag = "sync-conflict"

  public static func allModels(in context: ModelContext) throws -> [NoteModel] {
    try context.fetch(FetchDescriptor<NoteModel>())
  }

  public static func model(withID id: String, in context: ModelContext) throws -> NoteModel? {
    var descriptor = FetchDescriptor<NoteModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  public static func id(of model: NoteModel) -> String { model.id }

  public static func modifiedAt(of model: NoteModel) -> Date { model.utime }

  public static func payload(of note: NoteModel) -> NotePayload {
    let summary = note.frontMatter.summary.map {
      NotePayload.SummaryPayload(
        generationMethod: $0.generationMethod.rawValue, body: $0.body,
        ctime: SyncCoding.time($0.ctime), valid: $0.valid)
    }
    return NotePayload(
      id: note.id,
      body: note.markdown.body,
      title: note.markdown.title,
      ctime: SyncCoding.time(note.ctime),
      utime: SyncCoding.time(note.utime),
      bookmarked: note.bookmarked,
      protected: note.protected,
      subject: note.subject?.value,
      topic: note.topic?.value,
      tags: note.tags.map(\.value).sorted(),
      citations: note.citations
        .map { NotePayload.CitationLink(bibEntryID: $0.id, citationKey: $0.citationKey) }
        .sorted { $0.bibEntryID < $1.bibEntryID },
      citationStrategies: note.bibEntryStrategyMap.mapValues(\.rawValue),
      frontMatter: NotePayload.FrontMatterPayload(
        title: note.frontMatter.title,
        userDefinedId: note.frontMatter.userDefinedId,
        ignoreParsers: note.frontMatter.ignoreParsers,
        summary: summary)
    )
  }

  public static func insert(_ payload: NotePayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    let note = NoteModel(id: payload.id, markdown: MarkdownNote(body: payload.body))
    sync.modelContext.insert(note)
    return try apply(payload, to: note, in: sync)
  }

  public static func update(_ note: NoteModel, with payload: NotePayload, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    try apply(payload, to: note, in: sync)
  }

  public static func delete(_ note: NoteModel, in context: ModelContext) {
    context.delete(note)
  }

  public static func resolveLinks(
    of note: NoteModel, from payload: NotePayload, in sync: SyncApplyContext
  ) throws -> Bool {
    var waiting = false
    for link in payload.citations where !note.citations.contains(where: { $0.id == link.bibEntryID }) {
      if let entry = try bibEntry(for: link, in: sync.modelContext) {
        if !note.citations.contains(where: { $0.id == entry.id }) {
          note.citations.append(entry)
        }
      } else if sync.willArrive(BibEntrySync.self, id: link.bibEntryID) {
        waiting = true
      }
    }
    return !waiting
  }

  /// The remote text wins; keep this device's text as a separate note.
  public static func keepLosingLocalVersion(
    of note: NoteModel, against payload: NotePayload, in context: ModelContext
  ) throws {
    guard note.markdown.body != payload.body else { return }
    try insertConflictCopy(
      body: note.markdown.body, title: note.markdown.title, subject: note.subject?.value,
      topic: note.topic?.value, tags: note.tags.map(\.value), in: context)
  }

  /// This device's text wins; keep the remote text as a separate note.
  public static func keepLosingRemoteVersion(
    _ payload: NotePayload, against note: NoteModel, in context: ModelContext
  ) throws {
    guard note.markdown.body != payload.body else { return }
    try insertConflictCopy(
      body: payload.body, title: payload.title, subject: payload.subject, topic: payload.topic,
      tags: payload.tags, in: context)
  }

  // MARK: - Applying

  private static func apply(_ payload: NotePayload, to note: NoteModel, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    let context = sync.modelContext
    if note.markdown.body != payload.body {
      // The setter also marks the note for re-parsing, which rebuilds everything derived.
      note.markdown.body = payload.body
    }
    note.markdown.title = payload.title
    note.ctime = SyncCoding.date(payload.ctime)
    note.utime = SyncCoding.date(payload.utime)
    note.bookmarked = payload.bookmarked
    note.protected = payload.protected
    note.subject = try payload.subject.map { try TaggablesLookup.subject(named: $0, in: context) }
    note.topic = try payload.topic.map { try TaggablesLookup.topic(named: $0, in: context) }
    note.tags = try payload.tags.map { try TaggablesLookup.tag(named: $0, in: context) }
    note.bibEntryStrategyMap = payload.citationStrategies.compactMapValues {
      AppSchemaV1.BibEntrySaveStrategy(rawValue: $0)
    }
    applyFrontMatter(payload.frontMatter, to: note, in: context)

    var linked: [BibEntryModel] = []
    var waiting = false
    for link in payload.citations {
      if let entry = try bibEntry(for: link, in: context) {
        if !linked.contains(where: { $0.id == entry.id }) { linked.append(entry) }
      } else if sync.willArrive(BibEntrySync.self, id: link.bibEntryID) {
        waiting = true
      }
    }
    note.citations = linked
    return waiting ? .appliedWithMissingLinks : .applied
  }

  private static func applyFrontMatter(
    _ payload: NotePayload.FrontMatterPayload, to note: NoteModel, in context: ModelContext
  ) {
    let frontMatter = note.frontMatter
    frontMatter.title = payload.title
    frontMatter.userDefinedId = payload.userDefinedId
    frontMatter.ignoreParsers = payload.ignoreParsers
    guard let summaryPayload = payload.summary,
      let method = NoteSummaryGenerationMethod(rawValue: summaryPayload.generationMethod)
    else {
      if let summary = frontMatter.summary {
        frontMatter.summary = nil
        context.delete(summary)
      }
      return
    }
    let summary: NoteSummary
    if let existing = frontMatter.summary {
      summary = existing
    } else {
      summary = NoteSummary(
        generationMethod: method, body: summaryPayload.body,
        ctime: SyncCoding.date(summaryPayload.ctime))
      frontMatter.summary = summary
    }
    summary.generationMethod = method
    summary.body = summaryPayload.body
    summary.ctime = SyncCoding.date(summaryPayload.ctime)
    summary.valid = summaryPayload.valid
  }

  /// The local entry for a citation: by id, or by citation key when this device has the
  /// same entry under another id.
  private static func bibEntry(for link: NotePayload.CitationLink, in context: ModelContext)
    throws -> BibEntryModel?
  {
    if let byID = try BibEntrySync.model(withID: link.bibEntryID, in: context) {
      return byID
    }
    guard let key = link.citationKey else { return nil }
    return try BibEntryModel.fetchFirst(citationKey: key, in: context)
  }

  private static func insertConflictCopy(
    body: String, title: String?, subject: String?, topic: String?, tags: [String],
    in context: ModelContext
  ) throws {
    let copy = NoteModel(markdown: MarkdownNote(body: body))
    copy.markdown.title = title
    copy.markdown.isEdited = true
    copy.subject = try subject.map { try TaggablesLookup.subject(named: $0, in: context) }
    copy.topic = try topic.map { try TaggablesLookup.topic(named: $0, in: context) }
    copy.tags = try (tags + [conflictTag]).map { try TaggablesLookup.tag(named: $0, in: context) }
    context.insert(copy)
  }
}
