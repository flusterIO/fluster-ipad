import Foundation
import SwiftData

/// CloudKit-backed envelope for snapshots of the app's local SwiftData models.
/// The local schema stays optimized for app behavior; this schema deliberately
/// has no relationships, uniqueness constraints, or required attributes.
@Model
public final class CKModelRecord {
  public var recordID: String = ""
  public var modelType: String = ""
  @Attribute(.externalStorage) public var payload: Data = Data()
  public var updatedAt: Date = Date.distantPast

  public init(recordID: String, modelType: String, payload: Data, updatedAt: Date = .now) {
    self.recordID = recordID
    self.modelType = modelType
    self.payload = payload
    self.updatedAt = updatedAt
  }
}

public enum CKModels {
  public static var schema: Schema {
    Schema([CKModelRecord.self])
  }

  /// Creates an independent CloudKit-enabled store for the CloudKit-safe
  /// envelope model. Keep the app's regular SwiftData store local-only.
  public static func makeContainer() throws -> ModelContainer {
    let schema = self.schema
    let configuration = ModelConfiguration(
      "FlusterCloudKit",
      schema: schema,
      cloudKitDatabase: .automatic
    )
    return try ModelContainer(for: schema, configurations: [configuration])
  }

  /// Inserts or updates a converted snapshot without relying on a uniqueness
  /// constraint, which CloudKit-backed SwiftData stores do not support.
  public static func upsert(_ record: CKModelRecord, in context: ModelContext) throws {
    let recordID = record.recordID
    var descriptor = FetchDescriptor<CKModelRecord>(
      predicate: #Predicate { $0.recordID == recordID })
    descriptor.fetchLimit = 1
    if let existing = try context.fetch(descriptor).first {
      existing.modelType = record.modelType
      existing.payload = record.payload
      existing.updatedAt = record.updatedAt
    } else {
      context.insert(record)
    }
  }

  fileprivate static func encode(_ value: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
  }

  fileprivate static func record(
    _ type: String, id: String, values: [String: Any], updatedAt: Date = .now
  ) throws -> CKModelRecord {
    CKModelRecord(
      recordID: "\(type):\(id)", modelType: type,
      payload: try self.encode(values), updatedAt: updatedAt)
  }
}

private func cloudKitJSON<Value>(_ value: Value?) -> Any {
  guard let value else { return NSNull() }
  return value
}

extension AppSchemaV1.NoteModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "Note", id: self.id,
      values: [
        "id": self.id,
        "paper": self.paper.map {
          [
            "drawing": $0.drawing.base64EncodedString(), "markup": $0.markup.base64EncodedString(),
            "pageIndex": $0.pageIndex
          ]
        },
        "markdown": self.markdown.intoCloudKitPayload(),
        "frontMatter": self.frontMatter.intoCloudKitPayload(),
        "ctime": self.ctime.timeIntervalSince1970,
        "utime": self.utime.timeIntervalSince1970,
        "lastRead": self.lastRead.timeIntervalSince1970,
        "subject": cloudKitJSON(self.subject?.intoCloudKitPayload()),
        "topic": cloudKitJSON(self.topic?.intoCloudKitPayload()),
        "tags": self.tags.map { $0.intoCloudKitPayload() },
        "citations": self.citations.map { $0.intoCloudKitPayload() },
        "dictionaryEntries": self.dictionaryEntries.map { $0.intoCloudKitPayload() },
        "bookmarked": self.bookmarked,
        "bibEntryStrategyMap": self.bibEntryStrategyMap.mapValues(\.rawValue),
        "protected": self.protected,
        "r3_vec": self.r3_vec.intoCloudKit(),
        "equations": self.equations.map { $0.intoCloudKitPayload() }
      ], updatedAt: self.utime)
  }
}

extension AppSchemaV1.BibEntryModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "BibEntry", id: self.id, values: self.intoCloudKitPayload(), updatedAt: self.utime)
  }
}

extension AppSchemaV1.FrontMatter {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record("FrontMatter", id: self.id, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.NoteSummary {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "NoteSummary", id: "\(self.generationMethod.rawValue):\(self.ctime.timeIntervalSince1970)",
      values: self.intoCloudKitPayload(), updatedAt: self.ctime)
  }
}

extension AppSchemaV1.PaperModel {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record("Paper", id: recordID, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.R3AxisData {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record("R3AxisData", id: recordID, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.NoteVec3 {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record(
      "NoteVec3", id: recordID,
      values: [
        "x": self.x.intoCloudKitPayload(), "y": self.y.intoCloudKitPayload(),
        "z": self.z.intoCloudKitPayload(), "ctime": self.ctime.timeIntervalSince1970
      ], updatedAt: self.ctime)
  }
}

extension AppSchemaV1.MarkdownNote {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record("MarkdownNote", id: recordID, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.DictionaryEntryModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "DictionaryEntry", id: self.id, values: self.intoCloudKitPayload(), updatedAt: self.ctime)
  }
}

extension AppSchemaV1.FormattedCitation {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record("FormattedCitation", id: recordID, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.ComponentData {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "ComponentData", id: self.id,
      values: [
        "id": self.id, "data": self.data.base64EncodedString(),
        "lastRender": self.lastRender.timeIntervalSince1970
      ], updatedAt: self.lastRender)
  }
}

extension AppSchemaV1.TagModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "Tag", id: self.value, values: self.intoCloudKitPayload(), updatedAt: self.utime)
  }
}

extension AppSchemaV1.SubjectModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "Subject", id: self.value, values: self.intoCloudKitPayload(), updatedAt: self.utime)
  }
}

extension AppSchemaV1.TopicModel {
  public func intoCloudKit() throws -> CKModelRecord {
    try CKModels.record(
      "Topic", id: self.value, values: self.intoCloudKitPayload(), updatedAt: self.utime)
  }
}

extension AppSchemaV1.TocHeading {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record(
      "TocHeading", id: recordID,
      values: [
        "content": self.content, "depth": self.depth, "domId": self.domId
      ])
  }
}

extension AppSchemaV1.NoteToc {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record(
      "NoteToc", id: recordID,
      values: [
        "headings": self.headings.map {
          ["content": $0.content, "depth": $0.depth, "domId": $0.domId]
        }
      ])
  }
}

extension AppSchemaV1.AutoTaggable {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record(
      "AutoTaggable", id: recordID,
      values: [
        "glob": self.glob, "value": self.value, "settingType": self.settingType.rawValue
      ])
  }
}

extension AppSchemaV1.CodeSnippet {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record(
      "CodeSnippet", id: recordID,
      values: [
        "language": self.language, "label": cloudKitJSON(self.label),
        "content": self.content
      ])
  }
}

extension AppSchemaV1.Equation {
  public func intoCloudKit(recordID: String = UUID().uuidString) throws -> CKModelRecord {
    try CKModels.record("Equation", id: recordID, values: self.intoCloudKitPayload())
  }
}

extension AppSchemaV1.NoteSummary {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "generationMethod": self.generationMethod.rawValue, "body": self.body,
      "ctime": self.ctime.timeIntervalSince1970, "valid": self.valid
    ]
  }
}

extension AppSchemaV1.FrontMatter {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "id": self.id, "title": cloudKitJSON(self.title),
      "userDefinedId": cloudKitJSON(self.userDefinedId),
      "fsPath": cloudKitJSON(self.fsPath), "ignoreParsers": self.ignoreParsers,
      "summary": cloudKitJSON(self.summary?.intoCloudKitPayload())
    ]
  }
}

extension AppSchemaV1.PaperModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "markup": self.markup.base64EncodedString(), "drawing": self.drawing.base64EncodedString(),
      "pageIndex": self.pageIndex
    ]
  }
}

extension AppSchemaV1.R3AxisData {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "label": self.label, "desc": self.desc, "axis": self.R3AxisId.rawValue,
      "value": self.value, "valid": self.valid
    ]
  }
}

extension AppSchemaV1.MarkdownNote {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "body": self.body, "preParsedBody": cloudKitJSON(self.preParsedBody),
      "title": cloudKitJSON(self.title), "titlePlainText": cloudKitJSON(self.titlePlainText),
      "isEdited": self.isEdited, "plainText": cloudKitJSON(self.plainText),
      "requiresPlainTextUpdate": self.requiresPlainTextUpdate,
      "toc": cloudKitJSON(
        self.toc?.headings.map { ["content": $0.content, "depth": $0.depth, "domId": $0.domId] })
    ]
  }
}

extension AppSchemaV1.DictionaryEntryModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "id": self.id, "label": self.label, "body": self.body,
      "ctime": self.ctime.timeIntervalSince1970, "noteID": cloudKitJSON(self.note?.id)
    ]
  }
}

extension AppSchemaV1.FormattedCitation {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "formattedHtml": self.formattedHtml, "formattedPlainText": self.formattedPlainText,
      "cslFormatId": self.cslFormatId, "bibEntryID": cloudKitJSON(self.bibEntry?.id),
      "title": cloudKitJSON(self.title), "note": cloudKitJSON(self.note),
      "abstract": cloudKitJSON(self.abstract), "url": cloudKitJSON(self.url)
    ]
  }
}

extension AppSchemaV1.BibEntryModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "id": self.id, "citationKey": cloudKitJSON(self.citationKey),
      "data": self.data, "ctime": self.ctime.timeIntervalSince1970,
      "utime": self.utime.timeIntervalSince1970,
      "lastAccess": self.lastAccess.timeIntervalSince1970,
      "notes": self.notes.map(\.id), "title": self.title
    ]
  }
}

extension AppSchemaV1.TagModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "value": self.value, "caseInsensitive": self.caseInsensitive, "notes": self.notes.map(\.id),
      "ctime": self.ctime.timeIntervalSince1970, "utime": self.utime.timeIntervalSince1970,
      "lastAccess": self.lastAccess.timeIntervalSince1970, "color": self.color
    ]
  }
}

extension AppSchemaV1.SubjectModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "value": self.value, "caseInsensitive": self.caseInsensitive, "notes": self.notes.map(\.id),
      "ctime": self.ctime.timeIntervalSince1970, "utime": self.utime.timeIntervalSince1970,
      "lastAccess": self.lastAccess.timeIntervalSince1970, "color": self.color
    ]
  }
}

extension AppSchemaV1.TopicModel {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "value": self.value, "caseInsensitive": self.caseInsensitive, "notes": self.notes.map(\.id),
      "ctime": self.ctime.timeIntervalSince1970, "utime": self.utime.timeIntervalSince1970,
      "lastAccess": self.lastAccess.timeIntervalSince1970, "color": self.color
    ]
  }
}

extension AppSchemaV1.Equation {
  fileprivate func intoCloudKitPayload() -> [String: Any] {
    [
      "label": self.label, "desc": cloudKitJSON(self.desc),
      "mathJaxContent": self.mathJaxContent,
      "codeContent": self.codeContent.map {
        ["language": $0.language, "label": cloudKitJSON($0.label), "content": $0.content]
      }
    ]
  }
}
