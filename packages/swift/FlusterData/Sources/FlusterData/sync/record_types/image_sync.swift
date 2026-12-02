//
//  image_sync.swift
//  FlusterData
//
//  Syncs stored images, so a note's embedded images show on every device.
//

import Foundation
import SwiftData

public struct ImagePayload: SyncPayload {
  public var id: String
  public var name: String?
  /// The stored, web-embeddable bytes.
  public var data: Data
  /// `ImageFormat` raw values.
  public var format: String
  public var sourceFormat: String
  public var sourceHash: String
  public var width: Int?
  public var height: Int?
  public var altText: String?
  public var ctime: Double
  public var utime: Double
}

public enum ImageSync: SyncRecordType {
  public typealias Model = ImageModel
  public typealias Payload = ImagePayload

  public static let typeName = "Image"

  /// A payload naming an image format this version doesn't know.
  public struct UnknownFormat: Error, CustomStringConvertible {
    public let format: String
    public var description: String { "Unknown image format \"\(format)\"." }
  }

  public static func allModels(in context: ModelContext) throws -> [ImageModel] {
    try context.fetch(FetchDescriptor<ImageModel>())
  }

  public static func model(withID id: String, in context: ModelContext) throws -> ImageModel? {
    var descriptor = FetchDescriptor<ImageModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  public static func id(of model: ImageModel) -> String { model.id }

  public static func modifiedAt(of model: ImageModel) -> Date { model.utime }

  public static func payload(of image: ImageModel) -> ImagePayload {
    ImagePayload(
      id: image.id, name: image.name, data: image.data, format: image.format.rawValue,
      sourceFormat: image.sourceFormat.rawValue, sourceHash: image.sourceHash,
      width: image.width, height: image.height, altText: image.altText,
      ctime: SyncCoding.time(image.ctime), utime: SyncCoding.time(image.utime))
  }

  /// Hashes the raw bytes rather than the JSON payload, which would base64 the image
  /// on every sync.
  public static func fingerprint(of image: ImageModel) throws -> String {
    // Built in explicitly typed steps: as one untyped literal, the mix of `??`,
    // `.map(String.init)` and interpolation is too much for the type checker.
    let width: String = image.width.map { String($0) } ?? ""
    let height: String = image.height.map { String($0) } ?? ""
    let ctime: String = String(SyncCoding.time(image.ctime))
    let utime: String = String(SyncCoding.time(image.utime))
    var fields: [String] = []
    fields.append(image.name ?? "")
    fields.append(image.format.rawValue)
    fields.append(image.sourceFormat.rawValue)
    fields.append(image.sourceHash)
    fields.append(width)
    fields.append(height)
    fields.append(image.altText ?? "")
    fields.append(ctime)
    fields.append(utime)
    let metadata: String = fields.joined(separator: "|")
    return SyncCoding.sha256([Data(metadata.utf8), image.data])
  }

  public static func insert(_ payload: ImagePayload, in sync: SyncApplyContext) throws
    -> SyncApplyOutcome
  {
    let image = ImageModel(
      id: payload.id, name: payload.name, fsPath: nil, prepared: try prepared(payload),
      altText: payload.altText, ctime: SyncCoding.date(payload.ctime),
      utime: SyncCoding.date(payload.utime))
    sync.modelContext.insert(image)
    return .applied
  }

  public static func update(_ image: ImageModel, with payload: ImagePayload, in sync: SyncApplyContext)
    throws -> SyncApplyOutcome
  {
    image.apply(try prepared(payload), utime: SyncCoding.date(payload.utime))
    image.name = payload.name
    image.altText = payload.altText
    image.ctime = SyncCoding.date(payload.ctime)
    return .applied
  }

  public static func delete(_ image: ImageModel, in context: ModelContext) {
    context.delete(image)
  }

  private static func prepared(_ payload: ImagePayload) throws -> PreparedImage {
    guard let format = ImageFormat(rawValue: payload.format) else {
      throw UnknownFormat(format: payload.format)
    }
    guard let sourceFormat = ImageFormat(rawValue: payload.sourceFormat) else {
      throw UnknownFormat(format: payload.sourceFormat)
    }
    return PreparedImage(
      data: payload.data, format: format, sourceFormat: sourceFormat,
      sourceHash: payload.sourceHash, width: payload.width, height: payload.height)
  }
}
