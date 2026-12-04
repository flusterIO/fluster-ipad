//
//  note_editor_view.swift
//  Fluster
//
//  Created by Andrew on 12/1/26.
//

import ConundrumEditor
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit

/// The Markdown tab's editor.
///
/// With "Ghostty Editor (Experimental)" on and the Vim keymap, the note is edited in
/// ConundrumEditor (Helix, running in-process) next to a live preview, as in the desktop app.
/// Otherwise this is the split-view webview editor, unchanged.
struct NoteEditorView: View {
  @Binding var editingNote: NoteModel
  @Binding var fullScreenCover: MainFullScreenCover?
  @AppStorage(AppStorageKeys.useGhosttyEditor.rawValue) private var useGhosttyEditor: Bool = false
  @AppStorage(AppStorageKeys.editorKeymap.rawValue) private var editorKeymap: CodeEditorKeymap =
    .base

  var body: some View {
    Group {
      if useGhosttyEditor && editorKeymap == .vim {
        ConundrumNoteEditorView(editingNote: $editingNote)
      } else {
        MdxEditorWebview(
          editingNote: $editingNote,
          fullScreenCover: $fullScreenCover,
          onNavigateToNote: { _ in }
        )
        .scrollDisabled(true)
        // The webview holds both the editor and the preview, so a citation's PDF replaces all of
        // it. The webview stays loaded underneath, keeping unsaved edits.
        .pdfViewerHost()
      }
    }
    .renderingDiagnosticsOverlay(noteId: editingNote.id, noteBody: editingNote.markdown.body)
  }
}

/// ConundrumEditor (Helix) on the left, the standalone Conundrum preview on the right.
struct ConundrumNoteEditorView: View {
  @Binding var editingNote: NoteModel
  @Environment(\.modelContext) private var modelContext: ModelContext
  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @AppStorage(AppStorageKeys.editorSaveMethod.rawValue) private var editorSaveMethod:
    EditorSaveMethod = .onChange
  @AppStorage(AppStorageKeys.embeddedCslFile.rawValue) private var cslFile: EmbeddedCslFileSwift =
    .apa
  @AppStorage(AppStorageKeys.editorShowLineNumbers.rawValue) private var editorShowLineNumbers:
    Bool = true
  @AppStorage(AppStorageKeys.editorPreviewInterval.rawValue) private var previewInterval: Double =
    150
  /// When the last throttled parse started.
  @State private var lastPreviewParse: ContinuousClock.Instant?
  @State private var showPreview: Bool = true
  @State private var previewLoaded: Bool = false
  @State private var showEditNoteTaggables: Bool = false
  @State private var previewWebView: WKWebView = WKWebView(
    frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: getConfig()
  )
  private let uiParamsProvider = UIParamsProvider()
  private let previewSrcUrl = "/standalone_mdx_preview_ipad"

  /// The note's body for ConundrumEditor. Same write path as the webview editor's change events.
  private var noteBody: Binding<String> {
    Binding(
      get: { editingNote.markdown.body },
      set: { newValue in
        guard newValue != editingNote.markdown.body else { return }
        editingNote.markdown.body = newValue
        editingNote.setLastRead(setModified: true)
      }
    )
  }

  private var optionalNote: Binding<NoteModel?> {
    Binding(
      get: { editingNote },
      set: { newValue in
        if let note = newValue { editingNote = note }
      }
    )
  }

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      HStack(spacing: 0) {
        ConundrumEditor(
          text: noteBody, language: .cdrm, syntaxHighlighting: true,
          showLineNumbers: editorShowLineNumbers, vimMode: true
        )
        // A new Helix session per note, so cursor and undo history never cross notes.
        .id(editingNote.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        if showPreview {
          Divider()
          preview
            // A citation's PDF replaces the preview, so the note stays editable beside it.
            .pdfViewerHost(layouts: [.preview], canExpand: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      // Expanded, the PDF covers the editor too. Helix stays alive underneath.
      .pdfViewerHost(layouts: [.fullWidth], canExpand: true)
      // Quotes from a PDF. Helix can't report its cursor, so they go at the end of the note.
      .acceptsNoteInsertions(noteId: editingNote.id, placement: .end) { text in
        noteBody.wrappedValue = NoteInsertionCenter.appending(text, to: editingNote.markdown.body)
      }
      if !isPdfExpanded {
        FloatingButtonView(
          buttons: [
            FloatingButtonItem(
              id: "togglePreview",
              systemImage: showPreview ? "rectangle.righthalf.inset.filled" : "rectangle.split.2x1",
              action: {
                withAnimation { showPreview.toggle() }
              }
            ),
            FloatingButtonItem(
              id: "addTaggable",
              systemImage: "tag.fill",
              action: {
                withAnimation { showEditNoteTaggables.toggle() }
              }
            ),
            // Records into this note; the controls while recording float at the bottom.
            FloatingButtonItem(
              id: "recordAudio",
              systemImage: AudioRecorder.shared.isActive ? "stop.circle.fill" : "mic",
              action: {
                Task { await AudioRecorder.shared.toggle() }
              }
            ),
            FloatingButtonItem(
              id: "toggleBookmarked",
              systemImage: editingNote.bookmarked ? "bookmark.fill" : "bookmark",
              action: {
                editingNote.bookmarked.toggle()
              }
            )
          ]
        )
        .padding()
      }
    }
    // A PDF opened while the preview is hidden needs the preview's place to show in.
    .onChange(of: PdfViewerState.shared.pdfId) { _, id in
      if id != nil && !showPreview {
        withAnimation { showPreview = true }
      }
    }
    .task(id: editingNote.markdown.body, priority: .userInitiated) {
      // Helix reports every keystroke: parse at most once per `previewInterval`, and at least that
      // often while typing continues. Being keyed on the body, the next edit cancels this wait.
      if let last = lastPreviewParse {
        let wait = Duration.milliseconds(Int(previewInterval)) - (ContinuousClock.now - last)
        if wait > .zero {
          do {
            try await Task.sleep(for: wait)
          } catch {
            return
          }
        }
      }
      lastPreviewParse = .now
      do {
        try await editingNote.preParse(
          modelContext: modelContext,
          uiParams: uiParamsProvider.toParams(colorScheme: colorScheme)
        )
      } catch {
        // Mid-edit parse errors are expected; the preview keeps the last good render.
        return
      }
      // The preview container only re-renders by itself in on-change mode. Helix has no separate
      // save step, so the preview is kept live in on-save mode too.
      if editorSaveMethod == .onSave && previewLoaded && !Task.isCancelled {
        await pushParsedContentToPreview()
      }
    }
    .fullScreenCover(
      isPresented: $showEditNoteTaggables,
      content: {
        EditNoteTaggablesView(
          editingNote: $editingNote,
          open: $showEditNoteTaggables
        )
      }
    )
  }

  /// True while a PDF covers the whole editor, when the floating buttons would sit on top of it.
  private var isPdfExpanded: Bool {
    PdfViewerState.shared.isOpen && PdfViewerState.shared.layout == .fullWidth
  }

  private var preview: some View {
    ZStack {
      IosWebviewContainer(
        implementation: WebviewImplementation.mdxViewer,
        editingNote: optionalNote,
        webView: $previewWebView,
        show: $previewLoaded,
        url: URL.embeddedFlusterUrl(
          folder: "standalone_mdx_preview_ipad", fileName: "index_ipad.html"),
        messageHandlerKeys: [
          MdxPreviewWebviewActions.onTagClick.rawValue,
          MdxPreviewWebviewActions.requestNoteData.rawValue,
          SplitviewEditorWebviewActions.setWebviewLoaded.rawValue,
          SplitviewEditorWebviewActions.requestSplitviewEditorData.rawValue
        ],
        // Initial state is sent by IosWebviewContainer once the page's store has loaded.
        messageHandler: { _, _ in },
        onLoad: nil,
        srcUrl: previewSrcUrl
      )
      .disableAnimations()
      if !previewLoaded {
        ProgressView()
          .progressViewStyle(.circular)
          .scaleEffect(1.5)
      }
    }
  }

  private func pushParsedContentToPreview() async {
    var idx: UInt32 = 0
    let citations = editingNote.citations.compactMap { cit in
      idx += 1
      return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
    }
    try? await EditorState.setParsedMdxContent(
      parsedMdxContent: editingNote.markdown.preParsedBody ?? "",
      citations: citations,
      eval: previewWebView.evaluateJavaScript
    )
  }
}
