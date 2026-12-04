//
//  bib_entry_pdf_import.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import Foundation
import PDFKit
import SwiftData

/// Why a PDF couldn't be attached to a bibliography entry.
public enum PdfImportError: LocalizedError {
  case unreadable(fileName: String)
  case notAPdf(fileName: String)

  public var errorDescription: String? {
    switch self {
      case .unreadable(let name): "Fluster couldn't read “\(name)”."
      case .notAPdf(let name): "“\(name)” isn't a PDF Fluster can open. It may be damaged or password protected."
    }
  }
}

extension BibEntryModel {
  /// Stores the PDF at `url` (from a file importer or a drop) and links it to this entry, replacing
  /// any PDF linked before.
  ///
  /// The same file imported twice is stored once: a stored PDF with the same content is reused
  /// unless it already belongs to another entry.
  @discardableResult
  public func attachPdf(from url: URL, in modelContext: ModelContext) throws -> PdfModel {
    let fileName = url.lastPathComponent
    let accessing = url.startAccessingSecurityScopedResource()
    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      throw PdfImportError.unreadable(fileName: fileName)
    }
    guard PDFDocument(data: data) != nil else {
      throw PdfImportError.notAPdf(fileName: fileName)
    }
    let hash = SyncCoding.sha256(data)
    let entryId = self.id
    // Optional, to match `contentHash` in the predicate.
    let target: String? = hash
    let sameContent = FetchDescriptor<PdfModel>(predicate: #Predicate { $0.contentHash == target })
    let reusable = (try? modelContext.fetch(sameContent))?.first { pdf in
      pdf.bibEntry == nil || pdf.bibEntry?.id == entryId
    }
    let pdf: PdfModel
    if let reusable {
      pdf = reusable
    } else {
      pdf = PdfModel(data: data, fileName: fileName, contentHash: hash)
      modelContext.insert(pdf)
    }
    let previous = self.pdf
    attachPdf(pdf)
    if let previous, previous.id != pdf.id {
      Self.deleteIfUnused(previous, in: modelContext)
    }
    return pdf
  }

  /// Unlinks this entry's PDF, and deletes the stored copy unless it was synced from the notes
  /// directory (where the file itself decides whether it stays) or has markup. A PDF with markup
  /// is kept, so attaching the same file again brings the markup back with it.
  public func removePdf(in modelContext: ModelContext) {
    guard let pdf = self.pdf else { return }
    detachPdf()
    Self.deleteIfUnused(pdf, in: modelContext)
  }

  private static func deleteIfUnused(_ pdf: PdfModel, in modelContext: ModelContext) {
    if pdf.bibEntry == nil && pdf.fsPath == nil && !pdf.hasMarkup {
      modelContext.delete(pdf)
    }
  }
}
