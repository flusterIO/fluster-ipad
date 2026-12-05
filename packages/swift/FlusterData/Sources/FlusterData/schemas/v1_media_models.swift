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
    /// Drawings and markup on the PDF's pages, one per marked-up page. Kept apart from `data`,
    /// so the original document never changes and an edit syncs only that page.
    @Relationship(deleteRule: .cascade, inverse: \PdfMarkupModel.pdf)
    public var markups: [PdfMarkupModel] = []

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

  /// The PaperKit markup drawn on one page of a `PdfModel`: Apple Pencil drawings, shapes, text
  /// boxes, highlights and the rest, as `PaperMarkup.dataRepresentation()`.
  ///
  /// The markup is stored in the page's own coordinate space, `pageWidth` × `pageHeight` points
  /// with the origin at the top left, so it lines up at any zoom and on any device.
  ///
  /// A device whose PaperKit is too old to read `data` (it was written by a newer OS) shows
  /// `thumbnail` instead, read-only: Apple's recommended handling for newer markup.
  @Model
  public final class PdfMarkupModel {
    /// `<pdf id>#page<index>`: the same on every device, so two devices marking up the same page
    /// write the same record and sync resolves it like any other edit.
    @Attribute(.unique) public var id: String
    /// The page, from 0.
    public var pageIndex: Int
    /// `PaperMarkup.dataRepresentation()`.
    @Attribute(.externalStorage) public var data: Data
    /// A PNG of the markup alone, on a transparent background, at the page's size or larger.
    @Attribute(.externalStorage) public var thumbnail: Data? = nil
    /// The size of the page the markup was drawn on, in points.
    public var pageWidth: Double
    public var pageHeight: Double
    /// Text PaperKit recognized in the markup (`PaperMarkup.indexableContent`), for search.
    public var indexableText: String? = nil
    public var ctime: Date
    /// Set whenever the markup changes. Decides which edit wins when two devices change a page.
    public var utime: Date
    public var pdf: PdfModel? = nil

    public init(
      pdfId: String,
      pageIndex: Int,
      data: Data,
      thumbnail: Data? = nil,
      pageSize: CGSize,
      indexableText: String? = nil,
      ctime: Date = .now,
      utime: Date = .now
    ) {
      self.id = PdfMarkupModel.id(pdfId: pdfId, pageIndex: pageIndex)
      self.pageIndex = pageIndex
      self.data = data
      self.thumbnail = thumbnail
      self.pageWidth = pageSize.width
      self.pageHeight = pageSize.height
      self.indexableText = indexableText
      self.ctime = ctime
      self.utime = utime
    }

    /// The record id for a page: the same on every device.
    public static func id(pdfId: String, pageIndex: Int) -> String {
      "\(pdfId)#page\(pageIndex)"
    }

    public var pageSize: CGSize { CGSize(width: pageWidth, height: pageHeight) }
  }

  /// An audio recording, such as a lecture, made in Fluster or imported. Notes link to it (and to
  /// moments in it) with the `Audio` component (`<Audio id="lecture-4" />`) and `audio:` links
  /// (`[the proof](audio:lecture-4@12:30)`, see `AudioLink`), which open Fluster's player. Both
  /// use the recording's `name`, the id users see and set on the Assets page.
  ///
  /// The transcript is made on device by Apple's Speech framework, as timed segments
  /// (`AudioTranscriptSegment`), so a line of it can be played or linked to.
  @Model
  public final class AudioRecordingModel {
    @Attribute(.unique) public var id: String
    /// The id notes embed it by (`<Audio id="…" />`, `audio:…` links), set on the Assets page:
    /// letters, digits, `-` and `_` (see `AssetName`). Unique when set; `nil` for recordings made
    /// before names, which are embedded by `id`. Use `reference` for the one to write.
    public var name: String? = nil
    public var title: String
    /// The audio file's bytes.
    @Attribute(.externalStorage) public var data: Data
    /// The file's extension, which says how to read `data`. `m4a` (AAC) for recordings.
    public var fileExtension: String
    /// The length in seconds.
    public var duration: Double
    /// The note the recording was made in, if any.
    public var noteId: String? = nil
    /// `[AudioTranscriptSegment]` as JSON. `nil` until transcribed. See `transcript`.
    @Attribute(.externalStorage) public var transcriptData: Data? = nil
    /// The transcript as plain text, for search.
    @Attribute(.externalStorage) public var transcriptText: String? = nil
    /// The language it was transcribed in, as a BCP-47 identifier (`en-US`).
    public var transcriptLocale: String? = nil
    public var ctime: Date
    public var utime: Date

    public init(
      id: String? = nil,
      name: String? = nil,
      title: String,
      data: Data,
      fileExtension: String = "m4a",
      duration: Double,
      noteId: String? = nil,
      ctime: Date = .now,
      utime: Date = .now
    ) {
      self.id = id ?? UUID().uuidString
      self.name = name
      self.title = title
      self.data = data
      self.fileExtension = fileExtension
      self.duration = duration
      self.noteId = noteId
      self.ctime = ctime
      self.utime = utime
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
