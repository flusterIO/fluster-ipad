//
//  pdf_spotlight_indexer.swift
//  FlusterAI
//
//  Puts the user's PDFs in the app's Core Spotlight index next to their notes: the PDF's text,
//  the text PaperKit recognized in their markup, and the bibliography entry it belongs to. That
//  makes papers findable from system Spotlight and by the assistant's Spotlight search, and
//  picking one opens it in Fluster's PDF viewer.
//

import CoreSpotlight
import FlusterData
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Indexes stored PDFs (`PdfModel`) in Core Spotlight, re-indexing only those that changed.
@MainActor
public final class PdfSpotlightIndexer {
  public static let shared = PdfSpotlightIndexer()

  /// Domain of every PDF item.
  public static let pdfDomain = "com.fluster.pdf"
  /// Prefix of PDF item identifiers (`pdf:<PdfModel.id>`), which tells them apart from notes.
  public static let identifierPrefix = "pdf:"
  /// The longest stretch of a PDF's text that is indexed.
  private static let maxIndexedTextLength = 200_000

  private let index = CSSearchableIndex.default()
  /// Each indexed PDF's version (see `version(of:)`) when it was last indexed.
  private var indexedVersions: [String: Double]
  private var isSyncing = false

  private init() {
    indexedVersions = Self.loadState()
  }

  /// The Spotlight identifier for a PDF.
  public static func identifier(for pdfId: String) -> String { identifierPrefix + pdfId }

  /// The PDF id in a Spotlight identifier, or `nil` for a note's.
  public static func pdfId(fromIdentifier identifier: String) -> String? {
    identifier.hasPrefix(identifierPrefix) ? String(identifier.dropFirst(identifierPrefix.count)) : nil
  }

  /// Brings the index up to date with `pdfs`. Cheap when nothing changed.
  public func sync(pdfs: [PdfModel]) async {
    if isSyncing { return }
    isSyncing = true
    defer { isSyncing = false }

    var versions: [String: Double] = [:]
    var changed: [PdfModel] = []
    for pdf in pdfs {
      let version = Self.version(of: pdf)
      versions[pdf.id] = version
      if indexedVersions[pdf.id] != version {
        changed.append(pdf)
      }
    }
    let removed = indexedVersions.keys.filter { versions[$0] == nil }

    do {
      for pdf in changed {
        // One at a time: extracting a long paper's text takes a moment.
        let item = await Self.searchableItem(for: pdf)
        try await indexItems([item])
      }
      if !removed.isEmpty {
        try await deleteItems(withIdentifiers: removed.map(Self.identifier(for:)))
      }
      indexedVersions = versions
      Self.saveState(versions)
    } catch {
      print("PDF Spotlight indexing failed: \(error.localizedDescription)")
    }
  }

  /// Changes when the PDF, its entry or its markup does.
  private static func version(of pdf: PdfModel) -> Double {
    let markupTime = pdf.markups.map(\.utime.timeIntervalSince1970).max() ?? 0
    let entryTime = pdf.bibEntry?.utime.timeIntervalSince1970 ?? 0
    return max(pdf.utime.timeIntervalSince1970, markupTime, entryTime)
  }

  private static func searchableItem(for pdf: PdfModel) async -> CSSearchableItem {
    let attributes = CSSearchableItemAttributeSet(contentType: .pdf)
    let title = PdfText.title(of: pdf)
    attributes.title = title
    attributes.displayName = title
    let pdfText = await PdfText.extract(from: pdf.data, maxCharacters: maxIndexedTextLength)
    let markupText = pdf.markupIndexableText
    attributes.textContent = markupText.isEmpty ? pdfText : pdfText + "\n\n" + markupText
    if let key = pdf.bibEntry?.citationKey {
      attributes.keywords = [key]
    }
    attributes.pageCount = pdf.pageCount.map { NSNumber(value: $0) }
    attributes.contentCreationDate = pdf.ctime
    attributes.contentModificationDate = pdf.utime
    attributes.lastUsedDate = pdf.lastAccess
    return CSSearchableItem(
      uniqueIdentifier: identifier(for: pdf.id), domainIdentifier: pdfDomain,
      attributeSet: attributes)
  }

  private func indexItems(_ items: [CSSearchableItem]) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      index.indexSearchableItems(items) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  private func deleteItems(withIdentifiers identifiers: [String]) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      index.deleteSearchableItems(withIdentifiers: identifiers) { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      }
    }
  }

  // MARK: - State

  private static var stateURL: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("FlusterAssistant", isDirectory: true)
      .appendingPathComponent("pdf_spotlight_index_state_v1.json")
  }

  private static func loadState() -> [String: Double] {
    guard let url = stateURL, let data = try? Data(contentsOf: url) else { return [:] }
    return (try? JSONDecoder().decode([String: Double].self, from: data)) ?? [:]
  }

  private static func saveState(_ state: [String: Double]) {
    guard let url = stateURL else { return }
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: url, options: .atomic)
    } catch {
      print("Couldn't save the PDF Spotlight index state: \(error.localizedDescription)")
    }
  }
}

/// Text from stored PDFs, for search and the assistant.
public enum PdfText {
  /// The name to show for a PDF: its entry's title, the PDF's own title, or its file name.
  @MainActor
  public static func title(of pdf: PdfModel) -> String {
    if let entry = pdf.bibEntry, !entry.title.isEmpty, entry.title != "No title found" {
      return entry.title
    }
    if let title = pdf.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty { return title }
    return pdf.fileName ?? "Untitled PDF"
  }

  /// The PDF's text, page by page, up to `maxCharacters`. Read off the main actor: a long paper
  /// takes a moment.
  public static func extract(from data: Data, maxCharacters: Int) async -> String {
    await Task.detached(priority: .utility) {
      guard let document = PDFDocument(data: data) else { return "" }
      var text = ""
      for index in 0..<document.pageCount {
        guard text.count < maxCharacters else { break }
        if let pageText = document.page(at: index)?.string, !pageText.isEmpty {
          text += pageText + "\n\n"
        }
      }
      return String(text.prefix(maxCharacters))
    }.value
  }

  /// The text of pages `first...` (from 1), up to `maxCharacters`, each headed by its page label.
  public static func pages(
    of data: Data, first: Int, count: Int, maxCharacters: Int
  ) async -> (text: String, pageCount: Int) {
    await Task.detached(priority: .userInitiated) {
      guard let document = PDFDocument(data: data) else { return ("", 0) }
      let start = max(0, first - 1)
      let end = min(document.pageCount, start + max(1, count))
      var text = ""
      for index in start..<max(start, end) {
        guard let page = document.page(at: index) else { continue }
        let label = page.label?.trimmingCharacters(in: .whitespaces) ?? ""
        let heading = label.isEmpty || label == String(index + 1)
          ? "[Page \(index + 1)]" : "[Page \(index + 1), printed page \(label)]"
        text += heading + "\n" + (page.string ?? "") + "\n\n"
        if text.count >= maxCharacters { break }
      }
      return (String(text.prefix(maxCharacters)), document.pageCount)
    }.value
  }
}
