//
//  fs_sync_image_tests.swift
//  Fluster DesktopTests
//

import CoreGraphics
import FlusterData
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Fluster

struct FsSyncImagePlannerTests {
  private func entry(_ path: String, hash: String) -> FsManifestEntry {
    FsManifestEntry(
      relativePath: path,
      fileKind: FsNoteFileKind(relativePath: path) ?? .png,
      sizeBytes: 10,
      modifiedAtMs: 1_000,
      createdAtMs: nil,
      contentHash: hash,
      frontMatter: FsManifestFrontMatter(userDefinedId: nil, title: nil)
    )
  }

  private func image(_ id: String, path: String, hash: String) -> FsSyncImageSnapshot {
    FsSyncImageSnapshot(imageId: id, fsPath: path, sourceHash: hash)
  }

  private let planner = FsSyncImagePlanner(options: FsSyncOptions())

  @Test func createsUpdatesAndSkipsUnchanged() {
    let plan = planner.plan(
      manifest: [
        entry("new.png", hash: "1"), entry("same.jpg", hash: "2"), entry("changed.heic", hash: "3")
      ],
      images: [image("a", path: "same.jpg", hash: "2"), image("b", path: "changed.heic", hash: "old")])
    #expect(plan.creations.map(\.relativePath) == ["new.png"])
    #expect(plan.updates.map(\.imageId) == ["b"])
    #expect(plan.unchangedCount == 1)
    #expect(plan.pathsToFetch == ["new.png", "changed.heic"])
  }

  @Test func reportsMissingImagesOnlyForRequestedKinds() {
    let images = [image("a", path: "gone.png", hash: "1"), image("b", path: "gone.svg", hash: "2")]
    #expect(planner.plan(manifest: [], images: images).missing.map(\.imageId) == ["a", "b"])

    var options = FsSyncOptions()
    options.fileKinds = [.cdrm, .png]
    let onlyPng = FsSyncImagePlanner(options: options).plan(manifest: [], images: images)
    #expect(onlyPng.missing.map(\.imageId) == ["a"])
  }

  @Test func routesKindsToTheRightCategory() {
    #expect(FsNoteFileKind(relativePath: "a/b.JPG") == .jpeg)
    #expect(FsNoteFileKind(relativePath: "b.tif") == .tiff)
    guard case .note = FsNoteFileKind.cdrm.category else {
      Issue.record("cdrm should be a note")
      return
    }
    guard case .image(let format) = FsNoteFileKind.heic.category else {
      Issue.record("heic should be an image")
      return
    }
    #expect(format == .heic)
  }
}

struct ImageFormatConverterTests {
  /// A tiny opaque image encoded in `type`.
  private func makeImage(_ type: UTType, width: Int = 3, height: Int = 2) throws -> Data {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let output = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(output as CFMutableData, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return output as Data
  }

  @Test func passesWebFormatsThroughUnchanged() throws {
    let png = try makeImage(.png)
    let prepared = try ImageFormatConverter.prepare(data: png, sourceFormat: .png)
    #expect(prepared.data == png)
    #expect(prepared.format == .png)
    #expect(prepared.width == 3)
    #expect(prepared.height == 2)
    #expect(prepared.sourceHash == ImageFormatConverter.sha256Hex(png))
  }

  @Test func convertsUnsupportedFormats() throws {
    let tiff = try makeImage(.tiff)
    let prepared = try ImageFormatConverter.prepare(data: tiff, sourceFormat: .tiff)
    #expect(prepared.format == .jpeg)
    #expect(prepared.sourceFormat == .tiff)
    #expect(prepared.sourceHash == ImageFormatConverter.sha256Hex(tiff))
    #expect(prepared.width == 3)
  }

  @Test func rejectsGarbage() {
    #expect(throws: ImageConversionError.undecodable(.bmp)) {
      try ImageFormatConverter.prepare(data: Data([1, 2, 3]), sourceFormat: .bmp)
    }
  }

  @Test func resolvesExtensionAliases() {
    #expect(ImageFormat(path: "photos/cat.JPG") == .jpeg)
    #expect(ImageFormat(path: "scan.tif") == .tiff)
    #expect(ImageFormat(path: "notes.cdrm") == nil)
  }
}
