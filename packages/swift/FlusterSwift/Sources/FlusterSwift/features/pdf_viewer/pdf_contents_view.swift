//
//  pdf_contents_view.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterAI
import FlusterData
import PDFKit
import SwiftData
import SwiftUI

/// A PDF's contents, for finding your way back into it: its outline (the bookmarks the publisher
/// gave it), the pages you've marked up, and the notes that quote it. Choosing a row turns to the
/// page or opens the note.
struct PdfContentsView: View {
  let document: PDFDocument
  let pdf: PdfModel
  let controller: PdfViewController
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  /// Notes whose source links to this PDF (quotes added from it), newest first.
  @State private var quotingNotes: [NoteModel] = []

  private var outline: [OutlineRow] {
    guard let root = document.outlineRoot else { return [] }
    var rows: [OutlineRow] = []
    func walk(_ item: PDFOutline, depth: Int) {
      for index in 0..<item.numberOfChildren {
        guard let child = item.child(at: index) else { continue }
        let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !title.isEmpty, let page = child.destination?.page {
          rows.append(
            OutlineRow(
              id: rows.count, title: title, depth: depth, pageIndex: document.index(for: page)))
        }
        // Three levels is plenty in a popover.
        if depth < 2 { walk(child, depth: depth + 1) }
      }
    }
    walk(root, depth: 0)
    return rows
  }

  private var markedPages: [PdfMarkupModel] {
    pdf.markups.sorted { $0.pageIndex < $1.pageIndex }
  }

  var body: some View {
    let outline = outline
    let markedPages = markedPages
    List {
      if !outline.isEmpty {
        Section("Contents") {
          ForEach(outline) { row in
            Button {
              turn(to: row.pageIndex)
            } label: {
              HStack {
                Text(row.title)
                  .lineLimit(2)
                  .padding(.leading, CGFloat(row.depth) * 14)
                Spacer(minLength: 8)
                Text(pageLabel(row.pageIndex))
                  .monospacedDigit()
                  .foregroundStyle(.secondary)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
      }
      if !markedPages.isEmpty {
        Section("Marked Up") {
          ForEach(markedPages) { markup in
            Button {
              turn(to: markup.pageIndex)
            } label: {
              HStack(spacing: 10) {
                PdfPageThumbnail(document: document, pageIndex: markup.pageIndex, markup: markup)
                VStack(alignment: .leading, spacing: 2) {
                  Text("Page \(pageLabel(markup.pageIndex))")
                  if let text = markup.indexableText?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !text.isEmpty
                  {
                    Text(text)
                      .font(.caption)
                      .foregroundStyle(.secondary)
                      .lineLimit(2)
                  }
                }
                Spacer(minLength: 0)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
      }
      if !quotingNotes.isEmpty {
        Section("Quoted In") {
          ForEach(quotingNotes) { note in
            Button {
              dismiss()
              FlusterIntentRouter.shared.openNote(id: note.id)
            } label: {
              Label(note.markdown.title ?? "Untitled note", systemImage: "note.text")
                .lineLimit(1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
      }
      if outline.isEmpty && markedPages.isEmpty && quotingNotes.isEmpty {
        ContentUnavailableView {
          Label("Nothing Here Yet", systemImage: "list.bullet.rectangle")
        } description: {
          Text("This PDF has no table of contents. Pages you mark up and notes you quote it in will be listed here.")
        }
      }
    }
    #if os(macOS)
      .listStyle(.sidebar)
    #else
      .listStyle(.insetGrouped)
    #endif
    .frame(minWidth: 300, idealWidth: 340, minHeight: 320, idealHeight: 460)
    .task(id: pdf.id) {
      quotingNotes = findQuotingNotes()
    }
  }

  private func turn(to pageIndex: Int) {
    controller.goToPage(pageIndex)
    dismiss()
  }

  private func pageLabel(_ index: Int) -> String {
    let label = document.page(at: index)?.label?.trimmingCharacters(in: .whitespaces) ?? ""
    return label.isEmpty ? String(index + 1) : label
  }

  /// Notes that link to this PDF, as quotes added from it do (`fluster-pdf://open?id=…`).
  private func findQuotingNotes() -> [NoteModel] {
    let needle = "fluster-pdf://open?id=\(pdf.id)"
    let notes = (try? modelContext.fetch(FetchDescriptor<NoteModel>())) ?? []
    return notes.filter { $0.markdown.body.contains(needle) }
      .sorted { $0.utime > $1.utime }
  }
}

/// A row in the outline.
private struct OutlineRow: Identifiable {
  let id: Int
  let title: String
  let depth: Int
  let pageIndex: Int
}

/// A small picture of a page with its markup on top.
private struct PdfPageThumbnail: View {
  let document: PDFDocument
  let pageIndex: Int
  let markup: PdfMarkupModel

  private static let size = CGSize(width: 44, height: 58)

  var body: some View {
    ZStack {
      if let page = document.page(at: pageIndex) {
        image(page.thumbnail(of: Self.size, for: .cropBox))
      }
      if let png = markup.thumbnail, let markupImage = PdfMarkupRendering.cgImage(fromPNG: png) {
        Image(decorative: markupImage, scale: 1)
          .resizable()
          .aspectRatio(contentMode: .fit)
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .background(.white)
    .clipShape(.rect(cornerRadius: 3))
    .overlay(RoundedRectangle(cornerRadius: 3).stroke(.separator))
  }

  #if os(macOS)
    private func image(_ image: NSImage) -> some View {
      Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
    }
  #else
    private func image(_ image: UIImage) -> some View {
      Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
    }
  #endif
}
