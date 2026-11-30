//
//  test_support.swift
//  FlusterDataTests
//
//  Shared fixtures for the database tests. Every test builds its own store, so
//  tests never share state and can run in any order.
//

import ConundrumSwift
import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

@testable import FlusterData

/// An isolated store for one test.
@MainActor
struct TestStore {
  let container: ModelContainer
  var context: ModelContext { container.mainContext }

  /// The app's local schema, in memory, built exactly the way the apps build it.
  static func inMemory() throws -> TestStore {
    let schema = Schema(AppSchemaV1.models)
    let configuration = ModelConfiguration(
      schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    return TestStore(
      container: try ModelContainer(
        for: schema, migrationPlan: AppDataMigrationPlan.self, configurations: [configuration]))
  }

  /// The app's local schema in a SQLite file at `url`, for tests that reopen the store.
  static func onDisk(at url: URL) throws -> TestStore {
    let schema = Schema(AppSchemaV1.models)
    let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
    return TestStore(
      container: try ModelContainer(
        for: schema, migrationPlan: AppDataMigrationPlan.self, configurations: [configuration]))
  }

  /// The CloudKit envelope schema, in memory and without CloudKit, so tests need no entitlements.
  static func cloudKitInMemory() throws -> TestStore {
    let configuration = ModelConfiguration(
      schema: CKModels.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    return TestStore(
      container: try ModelContainer(for: CKModels.schema, configurations: [configuration]))
  }

  func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
    try context.fetchCount(FetchDescriptor<T>())
  }

  func all<T: PersistentModel>(_ type: T.Type) throws -> [T] {
    try context.fetch(FetchDescriptor<T>())
  }
}

/// A fresh temporary directory, removed when the returned value is deinitialized.
final class TemporaryDirectory {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory
      .appendingPathComponent("FlusterDataTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }
}

enum Fixtures {
  static let einsteinBibtex = """
    @article{einstein1905,
        title = {On the electrodynamics of moving bodies},
        author = {Einstein, Albert},
        journal = {Annalen der physik},
        year = {1905},
    }
    """

  static let poundRebkaBibtex = """
    @article{PoundRebka,
        title = {Apparent Weight of Photons},
        author = {Pound, R. V. and Rebka, G. A.},
        journal = {Phys. Rev. Lett.},
        year = {1960},
    }
    """

  /// The result the Conundrum parser would hand `NoteModel.applyMdxParsingResults`.
  /// `title` defaults to non-nil so tests don't depend on the title parser.
  static func parsingResult(
    content: String = "# Body",
    title: String? = "A title",
    summary: String? = nil,
    userDefinedId: String? = nil,
    tags: [String] = [],
    citationKeys: [String] = [],
    dictionary: [(label: String, body: String)] = []
  ) -> MdxParsingResult {
    MdxParsingResult(
      noteId: nil,
      content: content,
      tags: tags.map { TagResult(body: $0) },
      frontMatter: FrontMatterResult(
        ignoredParsers: [], title: title, userDefinedId: userDefinedId, filePath: nil, topic: nil,
        subject: nil, summary: summary),
      orderedCitationKeys: citationKeys,
      dictionaryEntries: dictionary.map { DictionaryEntryResult(label: $0.label, body: $0.body) },
      outgoingLinks: [],
      toc: [],
      ignoreAllParsers: false,
      aiSecondaryParseRequests: [],
      eqRefMap: [:],
      warnings: [],
      footnotes: [:],
      includedComponents: []
    )
  }

  /// A note that owns one of everything a note can own.
  static func fullyPopulatedNote() -> NoteModel {
    let equation = Equation(label: "eq:energy", desc: "Mass-energy", mathJaxContent: "E = mc^2", codeContent: [])
    equation.codeContent = [
      CodeSnippet(language: "python", content: "e = m * c**2", label: "energy", equation: equation)
    ]
    let note = NoteModel(
      drawing: [PaperModel(markup: Data([1]), pageIndex: 0), PaperModel(markup: Data([2]), pageIndex: 1)],
      markdown: MarkdownNote(body: "# Body"),
      equations: [equation]
    )
    let toc = NoteToc(headings: [], note: note.markdown)
    toc.headings = [TocHeading(content: "Body", depth: 1, domId: "body", toc: toc)]
    note.markdown.toc = toc
    note.frontMatter.setSummary(body: "A summary", generationMethod: .frontMatter)
    note.dictionaryEntries = [
      DictionaryEntryModel(id: UUID().uuidString, label: "Geodesic", body: "Shortest path")
    ]
    return note
  }

  /// A PDF with `pages` blank pages and an optional title in its metadata.
  static func pdf(pages: Int, title: String? = nil) -> Data {
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    var box = CGRect(x: 0, y: 0, width: 200, height: 200)
    let info: CFDictionary? = title.map { [kCGPDFContextTitle: $0] as CFDictionary }
    let context = CGContext(consumer: consumer, mediaBox: &box, info)!
    for _ in 0..<pages {
      context.beginPDFPage(nil)
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  /// A small solid-color raster image encoded as `type`.
  static func image(_ type: UTType, width: Int = 4, height: Int = 3, opaque: Bool = true) -> Data {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: alpha.rawValue)!
    context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: opaque ? 1 : 0.5)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = context.makeImage()!
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
      output as CFMutableData, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return output as Data
  }

  static let svg = Data(
    #"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>"#
      .utf8)
}
