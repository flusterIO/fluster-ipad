//
//  media_model_tests.swift
//  FlusterDataTests
//

import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers

@testable import FlusterData

@MainActor
@Suite("PdfModel")
struct PdfModelTests {
  @Test func derivesPageCountTitleAndSize() {
    let data = Fixtures.pdf(pages: 3, title: "On the Gravitational Nature of Time")
    let pdf = PdfModel(data: data, fileName: "paper.pdf")
    #expect(pdf.pageCount == 3)
    #expect(pdf.title == "On the Gravitational Nature of Time")
    #expect(pdf.byteCount == data.count)
  }

  @Test func anExplicitTitleWins() {
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1, title: "Embedded"), title: "Mine")
    #expect(pdf.title == "Mine")
  }

  @Test func invalidDataStillSavesWithoutDerivedFields() throws {
    let store = try TestStore.inMemory()
    let pdf = PdfModel(data: Data("not a pdf".utf8))
    store.context.insert(pdf)
    try store.context.save()
    #expect(pdf.pageCount == nil)
    #expect(try store.count(PdfModel.self) == 1)
  }

  @Test func replacingDataUpdatesInPlace() throws {
    let store = try TestStore.inMemory()
    let pdf = PdfModel(data: Fixtures.pdf(pages: 1))
    store.context.insert(pdf)
    try store.context.save()
    pdf.utime = .distantPast

    let newData = Fixtures.pdf(pages: 4)
    pdf.replaceData(newData, contentHash: "abc")
    try store.context.save()

    #expect(try store.count(PdfModel.self) == 1)
    #expect(pdf.pageCount == 4)
    #expect(pdf.byteCount == newData.count)
    #expect(pdf.contentHash == "abc")
    #expect(pdf.utime > .distantPast)
  }
}

@MainActor
@Suite("ImageModel")
struct ImageModelTests {
  @Test func savesByNameAndLooksUpByName() throws {
    let store = try TestStore.inMemory()
    let png = Fixtures.image(.png)
    let image = try ImageModel.save(
      data: png, sourceFormat: .png, name: "diagram", altText: "A diagram", in: store.context)
    try store.context.save()

    let found = try #require(try ImageModel.lookup("diagram", in: store.context))
    #expect(found === image)
    #expect(found.data == png)
    #expect(found.format == .png)
    #expect(found.width == 4)
    #expect(found.height == 3)
    #expect(found.altText == "A diagram")
    #expect(found.sourceHash == ImageFormatConverter.sha256Hex(png))
  }

  @Test func savingTheSameNameAgainUpdatesInsteadOfDuplicating() throws {
    let store = try TestStore.inMemory()
    let first = try ImageModel.save(
      data: Fixtures.image(.png), sourceFormat: .png, name: "diagram", in: store.context)
    try store.context.save()
    let replacement = Fixtures.image(.png, width: 8, height: 8)
    let second = try ImageModel.save(
      data: replacement, sourceFormat: .png, name: "diagram", in: store.context)
    try store.context.save()

    #expect(first === second)
    #expect(try store.count(ImageModel.self) == 1)
    #expect(second.data == replacement)
    #expect(second.width == 8)
  }

  @Test func looksUpSyncedImagesByNormalizedPath() throws {
    let store = try TestStore.inMemory()
    let prepared = try ImageFormatConverter.prepare(data: Fixtures.image(.png), sourceFormat: .png)
    let image = ImageModel(fsPath: "./assets//diagrams/./triangle.png", prepared: prepared)
    store.context.insert(image)
    try store.context.save()

    #expect(image.fsPath == "assets/diagrams/triangle.png")
    #expect(try ImageModel.lookup("assets/diagrams/triangle.png", in: store.context) === image)
    #expect(try ImageModel.lookup("/assets/diagrams/triangle.png", in: store.context) === image)
    #expect(try ImageModel.lookup("assets/other.png", in: store.context) == nil)
    #expect(try ImageModel.lookup("   ", in: store.context) == nil)
  }

  @Test func namesTakePriorityOverPaths() throws {
    let store = try TestStore.inMemory()
    let prepared = try ImageFormatConverter.prepare(data: Fixtures.image(.png), sourceFormat: .png)
    let byPath = ImageModel(fsPath: "logo", prepared: prepared)
    let byName = ImageModel(name: "logo", prepared: prepared)
    store.context.insert(byPath)
    store.context.insert(byName)
    try store.context.save()

    #expect(try ImageModel.lookup("logo", in: store.context) === byName)
  }

  @Test func nameAvailabilityIgnoresTheImageItself() throws {
    let store = try TestStore.inMemory()
    let image = try ImageModel.save(
      data: Fixtures.image(.png), sourceFormat: .png, name: "diagram", in: store.context)
    try store.context.save()

    #expect(try ImageModel.isNameAvailable("diagram", in: store.context) == false)
    #expect(try ImageModel.isNameAvailable("diagram", excluding: image.id, in: store.context))
    #expect(try ImageModel.isNameAvailable("other", in: store.context))
  }

  @Test func convertsFormatsTheWebviewCantRender() throws {
    let store = try TestStore.inMemory()
    let image = try ImageModel.save(
      data: Fixtures.image(.tiff), sourceFormat: .tiff, name: "scan", in: store.context)
    #expect(image.sourceFormat == .tiff)
    #expect(image.format.isWebEmbeddable)
    #expect(image.dataUrl.hasPrefix("data:\(image.format.mimeType);base64,"))
  }

  @Test func dataUrlRoundTrips() throws {
    let prepared = try ImageFormatConverter.prepare(data: Fixtures.svg, sourceFormat: .svg)
    let image = ImageModel(name: "icon", prepared: prepared)
    let encoded = try #require(image.dataUrl.split(separator: ",").last)
    #expect(Data(base64Encoded: String(encoded)) == Fixtures.svg)
    #expect(image.dataUrl.hasPrefix("data:image/svg+xml;base64,"))
  }
}

@Suite("ImageFormatConverter")
struct ImageFormatConverterTests {
  @Test(arguments: [ImageFormat.png, .jpeg, .gif])
  func passesWebFormatsThrough(format: ImageFormat) throws {
    let type: UTType = format == .jpeg ? .jpeg : format == .gif ? .gif : .png
    let data = Fixtures.image(type)
    let prepared = try ImageFormatConverter.prepare(data: data, sourceFormat: format)
    #expect(prepared.data == data)
    #expect(prepared.format == format)
    #expect(prepared.width == 4)
  }

  @Test func convertsOpaqueImagesToJpeg() throws {
    let tiff = Fixtures.image(.tiff)
    let prepared = try ImageFormatConverter.prepare(data: tiff, sourceFormat: .tiff)
    #expect(prepared.format == .jpeg)
    #expect(prepared.sourceFormat == .tiff)
    #expect(prepared.sourceHash == ImageFormatConverter.sha256Hex(tiff))
    #expect(prepared.width == 4)
    #expect(prepared.height == 3)
  }

  @Test func convertsTransparentImagesToPng() throws {
    let tiff = Fixtures.image(.tiff, opaque: false)
    let prepared = try ImageFormatConverter.prepare(data: tiff, sourceFormat: .tiff)
    #expect(prepared.format == .png)
  }

  @Test func keepsSvgAsIs() throws {
    let prepared = try ImageFormatConverter.prepare(data: Fixtures.svg, sourceFormat: .svg)
    #expect(prepared.data == Fixtures.svg)
    #expect(prepared.width == nil)
  }

  @Test func rejectsUndecodableData() {
    #expect(throws: ImageConversionError.undecodable(.bmp)) {
      try ImageFormatConverter.prepare(data: Data([1, 2, 3]), sourceFormat: .bmp)
    }
  }

  @Test func hashMatchesTheSha256ReferenceVector() {
    #expect(
      ImageFormatConverter.sha256Hex(Data("abc".utf8))
        == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  @Test func resolvesExtensionsAndAliases() {
    #expect(ImageFormat(path: "photos/cat.JPG") == .jpeg)
    #expect(ImageFormat(path: "scan.tif") == .tiff)
    #expect(ImageFormat(path: "a.heic") == .heic)
    #expect(ImageFormat(path: "notes.cdrm") == nil)
    #expect(ImageFormat(path: "no_extension") == nil)
    #expect(ImageFormat.allCases.allSatisfy { !$0.mimeType.isEmpty })
  }
}
