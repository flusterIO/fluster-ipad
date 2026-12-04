//
//  bib_entry_pdf_actions.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension View {
  /// Presents a PDF file picker for `target` whenever it's set, and attaches the chosen PDF to
  /// that entry. Use with `BibEntryPdfMenuItems` in context menus and swipe actions, whose content
  /// can't present anything itself.
  public func bibEntryPdfImporter(target: Binding<BibEntryModel?>) -> some View {
    modifier(BibEntryPdfImporterModifier(target: target))
  }
}

/// Menu items for an entry's PDF: Attach PDF… when it has none; Open, Replace… and Remove when it
/// does. `attach` should set the target of a `bibEntryPdfImporter`.
public struct BibEntryPdfMenuItems: View {
  let entry: BibEntryModel
  let attach: () -> Void
  @Environment(\.modelContext) private var modelContext

  public init(entry: BibEntryModel, attach: @escaping () -> Void) {
    self.entry = entry
    self.attach = attach
  }

  public var body: some View {
    if let pdf = entry.pdf {
      Button("Open PDF", systemImage: "doc.richtext") {
        PdfViewerState.shared.open(pdfId: pdf.id)
      }
      Button("Replace PDF…", systemImage: "arrow.triangle.2.circlepath", action: attach)
      Button("Remove PDF", systemImage: "minus.circle", role: .destructive) {
        withAnimation { entry.removePdf(in: modelContext) }
      }
    } else {
      Button("Attach PDF…", systemImage: "paperclip", action: attach)
    }
  }
}

/// A toolbar control for an entry's PDF: an Attach PDF button, or once one is attached, a PDF
/// menu with Open, Replace… and Remove. Brings its own file picker.
public struct BibEntryPdfToolbarButton: View {
  let entry: BibEntryModel
  @State private var importTarget: BibEntryModel?

  public init(entry: BibEntryModel) {
    self.entry = entry
  }

  public var body: some View {
    Group {
      if entry.pdf != nil {
        Menu {
          BibEntryPdfMenuItems(entry: entry, attach: { importTarget = entry })
        } label: {
          Label("PDF", systemImage: "doc.richtext.fill")
        }
        .help("The PDF linked to this entry")
      } else {
        Button {
          importTarget = entry
        } label: {
          Label("Attach PDF", systemImage: "paperclip")
        }
        .help("Link a PDF to this entry. Citations of it open the PDF.")
      }
    }
    .bibEntryPdfImporter(target: $importTarget)
  }
}

/// A small document icon for list rows whose entry has a linked PDF. Shows nothing otherwise.
public struct BibEntryPdfBadge: View {
  let entry: BibEntryModel

  public init(entry: BibEntryModel) {
    self.entry = entry
  }

  public var body: some View {
    if entry.pdf != nil {
      Image(systemName: "doc.richtext")
        .foregroundStyle(.secondary)
        .help("Has a linked PDF")
        .accessibilityLabel("Has a linked PDF")
    }
  }
}

private struct BibEntryPdfImporterModifier: ViewModifier {
  @Binding var target: BibEntryModel?
  @Environment(\.modelContext) private var modelContext
  @State private var isPresented = false
  /// The entry the open picker is for. Kept apart from `target`, which may be cleared as the
  /// picker closes, before its result arrives.
  @State private var entryForImport: BibEntryModel?
  @State private var errorMessage: String?

  func body(content: Content) -> some View {
    content
      .onChange(of: target?.id) { _, id in
        guard id != nil, let target else { return }
        entryForImport = target
        isPresented = true
      }
      .onChange(of: isPresented) { _, presented in
        if !presented { target = nil }
      }
      .fileImporter(isPresented: $isPresented, allowedContentTypes: [.pdf]) { result in
        guard let entry = entryForImport else { return }
        switch result {
          case .success(let url):
            do {
              try withAnimation { _ = try entry.attachPdf(from: url, in: modelContext) }
            } catch {
              errorMessage = error.localizedDescription
            }
          case .failure(let error):
            errorMessage = error.localizedDescription
        }
      }
      .alert(
        "Couldn't Attach PDF",
        isPresented: Binding(
          get: { errorMessage != nil },
          set: { if !$0 { errorMessage = nil } }
        )
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(errorMessage ?? "")
      }
  }
}
