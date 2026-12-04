//
//  pdf_viewer_panel.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import PDFKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A stored PDF with a compact bar above it: the title and page, page buttons, contents, quote,
/// markup, search, a menu with zoom and markup options, expand (beside the Ghostty editor) and
/// close.
///
/// **Quotes:** select text and choose Add Quote to Note (⇧⌘', or the PDF's context menu on the
/// Mac). The text lands in the note being edited as a block quote, credited with the entry's
/// citation and a page link that reopens the PDF at that page (`PdfQuote`,
/// `NoteInsertionCenter`). With no editor on screen it's copied instead.
///
/// **Markup** uses Apple's PaperKit, the markup in Notes and Preview: draw with Apple Pencil,
/// highlight, add shapes, text and signatures. It's stored apart from the PDF (one
/// `PdfMarkupModel` per page), syncs to every device, and can be hidden with Show Markup or
/// flattened into a copy of the PDF with Export with Markup.
///
/// Usually shown by `.pdfViewerHost(…)` for the PDF in `PdfViewerState`.
public struct PdfViewerPanel: View {
  let pdfId: String
  /// Shows the expand button, for hosts beside an editor.
  let canExpand: Bool

  @Query private var pdfs: [PdfModel]
  @State private var controller = PdfViewController()
  @State private var document: PDFDocument?
  @State private var failedToLoad = false
  @State private var searchText = ""
  @State private var isSearching = false
  @FocusState private var searchFocused: Bool
  /// Whether markup is drawn over the pages at all. Remembered across PDFs and launches.
  @AppStorage(AppStorageKeys.pdfShowsMarkup.rawValue) private var showsMarkup = true
  /// Set while a page shows markup from a newer OS, which can be seen but not edited.
  @State private var hasNewerMarkup = false
  @State private var exportDocument: PdfExportDocument?
  @State private var isPreparingExport = false
  @State private var confirmsClearMarkup = false
  @State private var showsContents = false
  /// A short message after quoting ("Added to your note"), cleared after a moment.
  @State private var toast: String?
  @State private var toastTask: Task<Void, Never>?

  public init(pdfId: String, canExpand: Bool = false) {
    self.pdfId = pdfId
    self.canExpand = canExpand
    _pdfs = Query(filter: #Predicate<PdfModel> { $0.id == pdfId })
  }

  private var pdf: PdfModel? { pdfs.first }
  private var state: PdfViewerState { .shared }

  public var body: some View {
    VStack(spacing: 0) {
      header
      if isSearching {
        searchBar
          .transition(.move(edge: .top).combined(with: .opacity))
      }
      if hasNewerMarkup && showsMarkup {
        newerMarkupNotice
          .transition(.move(edge: .top).combined(with: .opacity))
      }
      Divider()
      content
    }
    .background(.background)
    .animation(.snappy(duration: 0.2), value: isSearching)
    .animation(.snappy(duration: 0.2), value: hasNewerMarkup)
    .onChange(of: showsMarkup) { _, shows in
      if !shows { state.isMarkingUp = false }
    }
    .onChange(of: pdfId) {
      hasNewerMarkup = false
    }
    // A page link (from a quote) for the PDF that's already open.
    .onChange(of: state.pageRequest) {
      controller.goToPage(state.page(for: pdfId))
    }
    .onAppear {
      controller.onQuoteAction = { action in
        quoteSelection(copyOnly: action == .copy)
      }
    }
    .overlay(alignment: .bottom) {
      if let toast {
        Text(toast)
          .font(.callout.weight(.medium))
          .padding(.horizontal, 14)
          .padding(.vertical, 9)
          .glassEffect(.regular, in: .capsule)
          .padding(.bottom, 18)
          .transition(.move(edge: .bottom).combined(with: .opacity))
          .accessibilityAddTraits(.isStaticText)
      }
    }
    .animation(.snappy, value: toast)
    .fileExporter(
      isPresented: Binding(
        get: { exportDocument != nil },
        set: { if !$0 { exportDocument = nil } }),
      document: exportDocument,
      contentType: .pdf,
      defaultFilename: "\(title) (Marked Up)"
    ) { _ in
      exportDocument = nil
    }
    .confirmationDialog(
      "Clear all markup on this PDF?", isPresented: $confirmsClearMarkup, titleVisibility: .visible
    ) {
      Button("Clear All Markup", role: .destructive) {
        controller.clearAllMarkup()
      }
    } message: {
      Text("Drawings, highlights, shapes and text on every page are deleted, on all your devices.")
    }
    .task(id: pdf?.contentHash ?? pdf.map { "\($0.byteCount)" } ?? pdfId) {
      load()
    }
  }

  // MARK: Content

  @ViewBuilder private var content: some View {
    if pdf == nil {
      ContentUnavailableView {
        Label("PDF Not Found", systemImage: "doc.questionmark")
      } description: {
        Text("This PDF is no longer in your library.")
      } actions: {
        Button("Close") { state.close() }
      }
    } else if let pdf, let document {
      PdfKitView(
        document: document, pdf: pdf, controller: controller,
        initialPage: state.page(for: pdfId), isMarkingUp: state.isMarkingUp, showsMarkup: showsMarkup,
        markupStamp: markupStamp(of: pdf), hasNewerMarkup: $hasNewerMarkup
      )
        .id(pdfId)
        .onChange(of: controller.currentPage) { _, page in
          state.setPage(page, for: pdfId)
        }
    } else if failedToLoad {
      ContentUnavailableView {
        Label("Couldn't Open PDF", systemImage: "exclamationmark.triangle")
      } description: {
        Text("The file may be damaged or password protected.")
      } actions: {
        Button("Close") { state.close() }
      }
    } else {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  /// Changes whenever any page's stored markup does.
  private func markupStamp(of pdf: PdfModel) -> [String] {
    pdf.markups.map { "\($0.id)@\($0.utime.timeIntervalSinceReferenceDate)" }.sorted()
  }

  private func load() {
    guard let pdf else { return }
    failedToLoad = false
    if let doc = PDFDocument(data: pdf.data) {
      document = doc
      pdf.lastAccess = .now
    } else {
      document = nil
      failedToLoad = true
    }
  }

  // MARK: Header

  private var title: String {
    if let t = pdf?.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty { return t }
    if let entry = pdf?.bibEntry, !entry.title.isEmpty { return entry.title }
    return pdf?.fileName ?? "PDF"
  }

  private var pageLabel: String? {
    guard controller.pageCount > 0 else { return nil }
    return "Page \(controller.currentPage + 1) of \(controller.pageCount)"
  }

  private var header: some View {
    HStack(spacing: 14) {
      Image(systemName: "doc.richtext")
        .foregroundStyle(.secondary)
        .imageScale(.large)
      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(.headline)
          .lineLimit(1)
          .truncationMode(.middle)
        if let pageLabel {
          Text(pageLabel)
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
        }
      }
      .help(title)
      Spacer(minLength: 8)
      controls
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .animation(.snappy, value: controller.currentPage)
  }

  private var controls: some View {
    HStack(spacing: 4) {
      ControlGroup {
        Button("Previous Page", systemImage: "chevron.up") { controller.previousPage() }
          .disabled(controller.currentPage == 0)
        Button("Next Page", systemImage: "chevron.down") { controller.nextPage() }
          .disabled(controller.currentPage + 1 >= controller.pageCount)
      }
      .fixedSize()
      iconButton("Contents", systemImage: "list.bullet.rectangle", isActive: showsContents) {
        showsContents.toggle()
      }
      .disabled(document == nil)
      .popover(isPresented: $showsContents, arrowEdge: .bottom) {
        if let document, let pdf {
          PdfContentsView(document: document, pdf: pdf, controller: controller)
        }
      }
      iconButton(
        NoteInsertionCenter.shared.hasEditor ? "Add Quote to Note" : "Copy as Quote",
        systemImage: "text.quote"
      ) {
        quoteSelection(copyOnly: false)
      }
      .disabled(controller.selectedQuote == nil)
      .keyboardShortcut("'", modifiers: [.command, .shift])
      iconButton(
        state.isMarkingUp ? "Done Marking Up" : "Mark Up",
        systemImage: state.isMarkingUp ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle",
        isActive: state.isMarkingUp
      ) {
        withAnimation(.snappy) { state.isMarkingUp.toggle() }
      }
      .disabled(document == nil || !showsMarkup)
      .keyboardShortcut("m", modifiers: [.command, .shift])
      iconButton(
        isSearching ? "Hide Search" : "Search", systemImage: "magnifyingglass",
        isActive: isSearching
      ) {
        isSearching.toggle()
        if isSearching {
          searchFocused = true
        } else {
          searchText = ""
          controller.clearSearch()
        }
      }
      moreMenu
      if canExpand {
        iconButton(
          state.layout == .fullWidth ? "Show Beside Editor" : "Expand to Full Width",
          systemImage: state.layout == .fullWidth
            ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        ) {
          withAnimation(.snappy) { state.toggleExpanded() }
        }
      }
      iconButton("Close PDF", systemImage: "xmark") {
        withAnimation(.snappy) { state.close() }
      }
    }
    .labelStyle(.iconOnly)
  }

  /// Zoom, then Show Markup, Export with Markup and Clear All Markup.
  private var moreMenu: some View {
    Menu {
      Section("Zoom") {
        Button("Zoom In", systemImage: "plus.magnifyingglass") { controller.zoomIn() }
        Button("Zoom Out", systemImage: "minus.magnifyingglass") { controller.zoomOut() }
        Button("Fit Width", systemImage: "arrow.left.and.right") { controller.zoomToFit() }
      }
      Divider()
      Toggle(isOn: $showsMarkup) {
        Label("Show Markup", systemImage: "eye")
      }
      Divider()
      Button {
        export()
      } label: {
        Label("Export with Markup…", systemImage: "square.and.arrow.up")
      }
      .disabled(document == nil || isPreparingExport)
      Button(role: .destructive) {
        confirmsClearMarkup = true
      } label: {
        Label("Clear All Markup…", systemImage: "trash")
      }
      .disabled(!(pdf?.hasMarkup ?? false))
    } label: {
      if isPreparingExport {
        ProgressView()
          .controlSize(.small)
      } else {
        Label("More", systemImage: showsMarkup ? "ellipsis.circle" : "eye.slash")
      }
    }
    .menuIndicator(.hidden)
    .fixedSize()
    .help(showsMarkup ? "Zoom and markup options" : "Zoom and markup options (markup is hidden)")
  }

  // MARK: Quotes

  /// Sends the selected text to the note being edited as a quote, or copies it.
  private func quoteSelection(copyOnly: Bool) {
    guard let quote = controller.selectedQuote, let pdf else { return }
    let source = quote.conundrumSource(
      citationKey: pdf.bibEntry?.citationKey, sourceTitle: title, pdfId: pdf.id)
    let outcome: NoteInsertionCenter.Outcome
    if copyOnly {
      NoteInsertionCenter.copyToClipboard(source)
      outcome = .copied
    } else {
      outcome = NoteInsertionCenter.shared.insert(source)
    }
    switch outcome {
      case .insertedAtCursor: show(toast: "Quote added to your note")
      case .appended: show(toast: "Quote added to the end of your note")
      case .copied: show(toast: "Quote copied. Paste it into a note.")
    }
  }

  private func show(toast message: String) {
    toastTask?.cancel()
    toast = message
    toastTask = Task {
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      toast = nil
    }
  }

  /// Flattens the markup into a copy of the PDF and offers to save it.
  private func export() {
    isPreparingExport = true
    Task {
      // Unsaved strokes are included: the store flattens what's on screen.
      let data = await controller.flattenedPDF()
      isPreparingExport = false
      if let data {
        exportDocument = PdfExportDocument(data: data)
      }
    }
  }

  /// Shown while a page's markup was made on a newer OS than this device's.
  private var newerMarkupNotice: some View {
    Label {
      Text("Some markup was made with a newer version of iPadOS or macOS. Update this device to edit it.")
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "arrow.down.app")
        .foregroundStyle(.tint)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(Color.accentColor.opacity(0.1))
  }

  private func iconButton(
    _ title: String, systemImage: String, isActive: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .help(title)
    #if os(iOS)
      .hoverEffect(.highlight)
    #endif
  }

  // MARK: Search

  private var searchBar: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
      TextField("Search this PDF", text: $searchText)
        .textFieldStyle(.plain)
        .focused($searchFocused)
        .onSubmit {
          // Return moves to the next match once a search has run.
          if controller.searchResults.isEmpty { controller.search(searchText) } else { controller.nextResult() }
        }
        .onChange(of: searchText) { _, newValue in
          controller.search(newValue)
        }
        #if os(iOS)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.search)
        #endif
      if !searchText.isEmpty {
        Text(
          controller.searchResults.isEmpty
            ? "No matches" : "\(controller.searchIndex + 1) of \(controller.searchResults.count)"
        )
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .fixedSize()
        ControlGroup {
          Button("Previous Match", systemImage: "chevron.up") { controller.previousResult() }
          Button("Next Match", systemImage: "chevron.down") { controller.nextResult() }
        }
        .labelStyle(.iconOnly)
        .fixedSize()
        .disabled(controller.searchResults.count < 2)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(Color.secondary.opacity(0.12), in: .rect(cornerRadius: 8))
    .padding(.horizontal, 10)
    .padding(.bottom, 8)
    #if os(macOS)
      .onExitCommand {
        isSearching = false
        searchText = ""
        controller.clearSearch()
      }
    #endif
  }
}

/// A flattened PDF, for `fileExporter`.
struct PdfExportDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.pdf] }

  let data: Data

  init(data: Data) {
    self.data = data
  }

  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.data = data
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
