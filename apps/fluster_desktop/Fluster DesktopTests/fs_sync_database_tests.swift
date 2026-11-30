//
//  fs_sync_database_tests.swift
//  Fluster DesktopTests
//
//  Runs the real sync service and SwiftData store against a fake Conundrum
//  server, checking what ends up in the database — especially that running the
//  same sync again never creates duplicates.
//

import ConundrumSwift
import CoreGraphics
import FlusterData
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers

@testable import Fluster

/// Serves a fixed notes directory, the way `conundrum_server_rs` would.
private nonisolated struct FakeNotesDirectory: FsSyncAPIProtocol {
  var notes: [String: String] = [:]
  var images: [String: Data] = [:]
  var modifiedAtMs: Int64 = 1_000

  func checkHealth() async throws -> ServerHealthResponse {
    ServerHealthResponse(
      status: "ok", serverVersion: "test",
      fsSyncProtocolVersion: FsSyncEndpoints.supportedProtocolVersion)
  }

  func fetchManifest(_ request: FsManifestRequest) async throws -> FsManifestResponse {
    let noteEntries = notes.map { path, body in
      FsManifestEntry(
        relativePath: path, fileKind: FsNoteFileKind(relativePath: path)!,
        sizeBytes: UInt64(body.utf8.count), modifiedAtMs: modifiedAtMs, createdAtMs: nil,
        contentHash: FsSyncContentHasher.hash(body),
        frontMatter: FsManifestFrontMatter(userDefinedId: nil, title: nil))
    }
    let imageEntries = images.map { path, data in
      FsManifestEntry(
        relativePath: path, fileKind: FsNoteFileKind(relativePath: path)!,
        sizeBytes: UInt64(data.count), modifiedAtMs: modifiedAtMs, createdAtMs: nil,
        contentHash: ImageFormatConverter.sha256Hex(data),
        frontMatter: FsManifestFrontMatter(userDefinedId: nil, title: nil))
    }
    return FsManifestResponse(
      protocolVersion: FsSyncEndpoints.supportedProtocolVersion, root: "/notes",
      generatedAtMs: modifiedAtMs,
      entries: (noteEntries + imageEntries).filter { request.fileKinds.contains($0.fileKind) }
        .sorted { $0.relativePath < $1.relativePath },
      skipped: [])
  }

  func fetchContents(_ request: FsContentsRequest) async throws -> FsContentsResponse {
    FsContentsResponse(
      protocolVersion: FsSyncEndpoints.supportedProtocolVersion,
      files: request.relativePaths.compactMap { path in
        notes[path].map {
          FsFileContent(
            relativePath: path, content: $0, contentHash: FsSyncContentHasher.hash($0),
            modifiedAtMs: modifiedAtMs, createdAtMs: nil)
        }
      },
      failures: [])
  }

  func fetchImageContents(_ request: FsContentsRequest) async throws -> FsImageContentsResponse {
    FsImageContentsResponse(
      protocolVersion: FsSyncEndpoints.supportedProtocolVersion,
      files: request.relativePaths.compactMap { path in
        images[path].map {
          FsImageContent(
            relativePath: path, fileKind: FsNoteFileKind(relativePath: path)!,
            dataBase64: $0.base64EncodedString(), contentHash: ImageFormatConverter.sha256Hex($0),
            modifiedAtMs: modifiedAtMs, createdAtMs: nil)
        }
      },
      failures: [])
  }
}

@MainActor
@Suite("File system sync → database")
struct FsSyncDatabaseTests {
  private let container: ModelContainer
  private var context: ModelContext { container.mainContext }

  init() throws {
    let schema = Schema(AppSchemaV1.models)
    container = try ModelContainer(
      for: schema,
      configurations: [
        ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
      ])
  }

  private func image(width: Int = 4, height: Int = 4, type: UTType = .png) -> Data {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
      output as CFMutableData, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return output as Data
  }

  @discardableResult
  private func sync(_ directory: FakeNotesDirectory, options: FsSyncOptions = FsSyncOptions())
    async throws -> FsSyncReport
  {
    let store = SwiftDataFsSyncNoteStore(
      modelContext: context,
      uiParams: UiParams(darkMode: true, fontScalar: 1, mathFontScalar: 1, syntaxTheme: .dracula))
    return try await FsSyncService(api: directory).sync(
      rootPath: "/notes", options: options, store: store, progress: { _ in })
  }

  private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
    try context.fetchCount(FetchDescriptor<T>())
  }

  private var directory: FakeNotesDirectory {
    FakeNotesDirectory(
      notes: [
        "physics/time.cdrm": "# Time\n\nNotes on time.",
        "physics/space.md": "# Space\n\nNotes on space."
      ],
      images: ["assets/diagram.png": image(), "assets/scan.tif": image(type: .tiff)])
  }

  @Test func firstSyncCreatesNotesAndImages() async throws {
    let report = try await sync(directory)
    #expect(report.createdCount == 2)
    #expect(report.imagesCreatedCount == 2)
    #expect(report.failures.isEmpty)
    #expect(try count(NoteModel.self) == 2)
    #expect(try count(ImageModel.self) == 2)

    let scan = try #require(try ImageModel.lookup("assets/scan.tif", in: context))
    #expect(scan.sourceFormat == .tiff)
    #expect(scan.format.isWebEmbeddable)
  }

  @Test func syncingAgainChangesNothing() async throws {
    try await sync(directory)
    let noteIds = Set(try context.fetch(FetchDescriptor<NoteModel>()).map(\.id))
    let imageIds = Set(try context.fetch(FetchDescriptor<ImageModel>()).map(\.id))

    for _ in 0..<2 {
      let report = try await sync(directory)
      #expect(report.changedCount == 0)
      #expect(report.unchangedCount == 2)
      #expect(report.imagesUnchangedCount == 2)
    }

    #expect(Set(try context.fetch(FetchDescriptor<NoteModel>()).map(\.id)) == noteIds)
    #expect(Set(try context.fetch(FetchDescriptor<ImageModel>()).map(\.id)) == imageIds)
    #expect(try count(MarkdownNote.self) == 2)
    #expect(try count(FrontMatter.self) == 2)
  }

  @Test func aChangedImageIsUpdatedInPlace() async throws {
    try await sync(directory)
    let before = try #require(try ImageModel.lookup("assets/diagram.png", in: context))
    let id = before.id

    var changed = directory
    changed.images["assets/diagram.png"] = image(width: 16, height: 16)
    changed.modifiedAtMs = 2_000
    let report = try await sync(changed)

    #expect(report.imagesUpdatedCount == 1)
    #expect(report.imagesCreatedCount == 0)
    #expect(try count(ImageModel.self) == 2)
    let after = try #require(try ImageModel.lookup("assets/diagram.png", in: context))
    #expect(after.id == id)
    #expect(after.width == 16)
  }

  @Test func aChangedNoteIsUpdatedInPlace() async throws {
    try await sync(directory)
    var changed = directory
    changed.notes["physics/time.cdrm"] = "# Time\n\nRevised."
    changed.modifiedAtMs = 2_000
    let report = try await sync(changed)

    #expect(report.updatedCount == 1)
    #expect(report.createdCount == 0)
    #expect(try count(NoteModel.self) == 2)
    #expect(try count(MarkdownNote.self) == 2)
  }

  @Test func deletedImagesFollowTheMissingFilePolicy() async throws {
    try await sync(directory)
    var options = FsSyncOptions()
    options.missingFilePolicy = .deleteNote
    var removed = directory
    removed.images.removeValue(forKey: "assets/scan.tif")

    let report = try await sync(removed, options: options)
    #expect(report.imagesRemovedCount == 1)
    #expect(try count(ImageModel.self) == 1)
    #expect(try ImageModel.lookup("assets/scan.tif", in: context) == nil)
  }

  @Test func keepNotePolicyLeavesMissingImagesAlone() async throws {
    try await sync(directory)
    var removed = directory
    removed.images.removeValue(forKey: "assets/scan.tif")

    let report = try await sync(removed)
    #expect(report.imagesRemovedCount == 0)
    #expect(try count(ImageModel.self) == 2)
  }

  @Test func detachingKeepsNamedImagesButDropsUnnamedOnes() async throws {
    try await sync(directory)
    let named = try #require(try ImageModel.lookup("assets/diagram.png", in: context))
    named.name = "diagram"
    try context.save()

    var options = FsSyncOptions()
    options.missingFilePolicy = .detachNote
    var removed = directory
    removed.images = ["other.png": image()]
    try await sync(removed, options: options)

    let kept = try #require(try ImageModel.lookup("diagram", in: context))
    #expect(kept.fsPath == nil)
    #expect(try ImageModel.lookup("assets/scan.tif", in: context) == nil)
    #expect(try count(ImageModel.self) == 2)  // "diagram" + the new other.png
  }

  @Test func anEmptyImageFolderIsNeverTreatedAsMassDeletion() async throws {
    try await sync(directory)
    var options = FsSyncOptions()
    options.missingFilePolicy = .deleteNote
    var noImages = directory
    noImages.images = [:]

    let report = try await sync(noImages, options: options)
    #expect(try count(ImageModel.self) == 2)
    #expect(report.warnings.contains { $0.message.contains("No image files were found") })
  }

  @Test func excludingImageKindsLeavesImagesUntouched() async throws {
    try await sync(directory)
    var options = FsSyncOptions()
    options.fileKinds = [.cdrm, .markdown, .mdx]
    options.missingFilePolicy = .deleteNote

    let report = try await sync(directory, options: options)
    #expect(report.imageChangedCount == 0)
    #expect(try count(ImageModel.self) == 2)
  }

  @Test func userNamedImagesArentTouchedBySync() async throws {
    try ImageModel.save(data: image(), sourceFormat: .png, name: "manual", in: context)
    try context.save()
    var options = FsSyncOptions()
    options.missingFilePolicy = .deleteNote

    try await sync(directory, options: options)
    #expect(try ImageModel.lookup("manual", in: context) != nil)
    #expect(try count(ImageModel.self) == 3)
  }
}

@MainActor
@Suite("Sync requires Fluster Pro")
struct FsSyncEntitlementTests {
  private let container: ModelContainer
  private let controller: FsSyncController

  init() throws {
    let schema = Schema(AppSchemaV1.models)
    container = try ModelContainer(
      for: schema,
      configurations: [
        ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
      ])
    controller = FsSyncController(api: FakeNotesDirectory(), modelContainer: container)
  }

  private func start() {
    controller.startSync(
      notesDirectory: "/notes", options: FsSyncOptions(), modelContext: container.mainContext,
      uiParams: UiParams(darkMode: true, fontScalar: 1, mathFontScalar: 1, syntaxTheme: .dracula))
  }

  @Test func syncIsUnavailableUntilEntitled() {
    #expect(controller.isEntitled == false)
    #expect(controller.canSync == false)

    controller.syncNow()
    start()
    #expect(controller.isRunning == false)
    #expect(controller.status == .idle)
  }

  @Test func entitlingAllowsSync() {
    controller.isEntitled = true
    #expect(controller.canSync)

    start()
    #expect(controller.isRunning)
    controller.cancel()
  }

  @Test func losingTheSubscriptionStopsSyncAndWatching() {
    controller.isEntitled = true
    start()
    controller.isEntitled = false
    #expect(controller.isWatching == false)
    #expect(controller.canSync == false)
  }
}
