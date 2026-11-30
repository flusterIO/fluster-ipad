//
//  v1_media_models.swift
//  FlusterData
//
//  PDFs and images stored in the database. Both keep their bytes in external
//  storage, and both can optionally track the file they were synced from.
//

import Foundation
import PDFKit
import SwiftData

extension AppSchemaV1 {
  /// The image encodings Fluster understands. `rawValue` is the canonical file
  /// extension.
  public enum ImageFormat: String, Codable, CaseIterable, Sendable {
    case png, jpeg, gif, webp, svg, avif, heic, heif, tiff, bmp

    /// Resolves a format from a file extension, accepting common aliases (`jpg`, `tif`).
    public init?(fileExtension: String) {
      switch fileExtension.lowercased() {
        case "jpg", "jpe": self = .jpeg
        case "tif": self = .tiff
        default: self.init(rawValue: fileExtension.lowercased())
      }
    }

    public init?(path: String) {
      guard let dot = path.lastIndex(of: "."), dot != path.endIndex else { return nil }
      self.init(fileExtension: String(path[path.index(after: dot)...]))
    }

    public var mimeType: String {
      switch self {
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        case .gif: return "image/gif"
        case .webp: return "image/webp"
        case .svg: return "image/svg+xml"
        case .avif: return "image/avif"
        case .heic: return "image/heic"
        case .heif: return "image/heif"
        case .tiff: return "image/tiff"
        case .bmp: return "image/bmp"
      }
    }

    /// Whether the note webview can render this format as-is. Everything else
    /// is converted before it is saved (see `ImageFormatConverter`).
    public var isWebEmbeddable: Bool {
      switch self {
        case .png, .jpeg, .gif, .webp, .svg, .avif: return true
        case .heic, .heif, .tiff, .bmp: return false
      }
    }
  }

  @Model
  public final class PdfModel {
    @Attribute(.unique) public var id: String
    @Attribute(.externalStorage) public var data: Data
    /// The original file name, e.g. `einstein_1905.pdf`.
    public var fileName: String? = nil
    /// Root-relative path when the PDF came from the notes directory.
    public var fsPath: String? = nil
    public var title: String? = nil
    public var pageCount: Int? = nil
    public var byteCount: Int
    /// Lowercase hex SHA-256 of `data`, for change detection when syncing.
    public var contentHash: String? = nil
    public var ctime: Date
    public var utime: Date
    public var lastAccess: Date
    /// The bibliography entry this PDF is the source document for, if any.
    @Relationship(deleteRule: .nullify, inverse: \BibEntryModel.pdf)
    public var bibEntry: BibEntryModel? = nil

    public init(
      id: String? = nil,
      data: Data,
      fileName: String? = nil,
      fsPath: String? = nil,
      title: String? = nil,
      contentHash: String? = nil,
      ctime: Date = .now,
      utime: Date = .now,
      lastAccess: Date = .now
    ) {
      self.id = id ?? UUID().uuidString
      self.data = data
      self.fileName = fileName
      self.fsPath = fsPath
      self.contentHash = contentHash
      self.byteCount = data.count
      self.ctime = ctime
      self.utime = utime
      self.lastAccess = lastAccess
      let document = PDFDocument(data: data)
      self.pageCount = document?.pageCount
      self.title = title ?? (document?.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
    }

    /// Replaces the stored document, refreshing the derived fields.
    public func replaceData(_ newData: Data, contentHash: String? = nil) {
      self.data = newData
      self.byteCount = newData.count
      self.contentHash = contentHash
      self.pageCount = PDFDocument(data: newData)?.pageCount
      self.utime = .now
    }
  }

  @Model
  public final class ImageModel {
    @Attribute(.unique) public var id: String
    /// A user-defined name the image can be embedded by. Unique when set; use
    /// `ImageModel.isNameAvailable` before assigning one.
    public var name: String? = nil
    /// Root-relative, `/`-separated path when the image was synced from the
    /// notes directory. Images can be looked up by this path.
    public var fsPath: String? = nil
    /// The stored, web-embeddable bytes. May differ from the source file when
    /// the source format had to be converted.
    @Attribute(.externalStorage) public var data: Data
    /// The format of `data`.
    public var format: ImageFormat
    /// The format of the original file or upload.
    public var sourceFormat: ImageFormat
    /// Lowercase hex SHA-256 of the *source* bytes, before any conversion. Sync
    /// compares this against the file's hash to detect changes.
    public var sourceHash: String
    public var width: Int? = nil
    public var height: Int? = nil
    public var byteCount: Int
    public var altText: String? = nil
    public var ctime: Date
    public var utime: Date
    public var lastAccess: Date

    public init(
      id: String? = nil,
      name: String? = nil,
      fsPath: String? = nil,
      prepared: PreparedImage,
      altText: String? = nil,
      ctime: Date = .now,
      utime: Date = .now
    ) {
      self.id = id ?? UUID().uuidString
      self.name = name
      self.fsPath = fsPath.map(ImageModel.normalizePath)
      self.data = prepared.data
      self.format = prepared.format
      self.sourceFormat = prepared.sourceFormat
      self.sourceHash = prepared.sourceHash
      self.width = prepared.width
      self.height = prepared.height
      self.byteCount = prepared.data.count
      self.altText = altText
      self.ctime = ctime
      self.utime = utime
      self.lastAccess = .now
    }

    /// Replaces the image's contents, e.g. when its synced file changed.
    public func apply(_ prepared: PreparedImage, utime: Date = .now) {
      self.data = prepared.data
      self.format = prepared.format
      self.sourceFormat = prepared.sourceFormat
      self.sourceHash = prepared.sourceHash
      self.width = prepared.width
      self.height = prepared.height
      self.byteCount = prepared.data.count
      self.utime = utime
    }

    /// A `data:` URL the note webview can use directly as an `<img src>`.
    public var dataUrl: String {
      "data:\(format.mimeType);base64,\(data.base64EncodedString())"
    }

    // MARK: - Lookup

    /// Finds an image by its user-defined name, falling back to its synced file
    /// path. This is the lookup notes should use when resolving an embed.
    public static func lookup(_ reference: String, in modelContext: ModelContext) throws
      -> ImageModel?
    {
      let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return nil }
      if let byName = try fetchFirst(byName: trimmed, in: modelContext) {
        return byName
      }
      return try fetchFirst(byPath: trimmed, in: modelContext)
    }

    public static func fetchFirst(byName name: String, in modelContext: ModelContext) throws
      -> ImageModel?
    {
      let target: String? = name
      var descriptor = FetchDescriptor<ImageModel>(predicate: #Predicate { $0.name == target })
      descriptor.fetchLimit = 1
      return try modelContext.fetch(descriptor).first
    }

    public static func fetchFirst(byPath path: String, in modelContext: ModelContext) throws
      -> ImageModel?
    {
      let target: String? = normalizePath(path)
      var descriptor = FetchDescriptor<ImageModel>(predicate: #Predicate { $0.fsPath == target })
      descriptor.fetchLimit = 1
      return try modelContext.fetch(descriptor).first
    }

    public static func isNameAvailable(
      _ name: String, excluding imageId: String? = nil, in modelContext: ModelContext
    ) throws -> Bool {
      guard let existing = try fetchFirst(byName: name, in: modelContext) else { return true }
      return existing.id == imageId
    }

    // MARK: - Saving

    /// Saves user-provided image bytes under a user-defined name, converting
    /// them if the format can't be embedded directly. Replaces the contents of
    /// an existing image with the same name.
    @discardableResult
    public static func save(
      data: Data, sourceFormat: ImageFormat, name: String, altText: String? = nil,
      in modelContext: ModelContext
    ) throws -> ImageModel {
      let prepared = try ImageFormatConverter.prepare(data: data, sourceFormat: sourceFormat)
      if let existing = try fetchFirst(byName: name, in: modelContext) {
        existing.apply(prepared)
        if let altText { existing.altText = altText }
        return existing
      }
      let image = ImageModel(name: name, prepared: prepared, altText: altText)
      modelContext.insert(image)
      return image
    }

    /// Canonical form for a root-relative path: `/`-separated with no empty or `.` segments.
    /// Matches the desktop sync's `FsSyncPath.normalize`.
    public static func normalizePath(_ path: String) -> String {
      path.split(separator: "/", omittingEmptySubsequences: true)
        .filter { $0 != "." }
        .joined(separator: "/")
    }
  }
}
