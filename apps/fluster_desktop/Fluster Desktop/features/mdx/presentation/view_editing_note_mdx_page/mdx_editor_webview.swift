//
//  mdx_editor_webview.swift
//  Fluster
//
//  Created by Andrew on 1/20/26.
//

import ConundrumEditor
import ConundrumSwift
import FlatBuffers
import FlusterData
import FlusterMdx
import FlusterSwift
import FlusterWebviewClients
import SwiftData
import SwiftUI
import WebKit
import Combine

struct MdxEditorWebview: View {
  var editingNoteId: String?
  @Environment(\.colorScheme) public var colorScheme
  @EnvironmentObject private var appState: AppState
  @Query private var notes: [NoteModel]
  @State private var showDeleteConfirmation: Bool = false

  var editingNote: NoteModel? {
    notes.isEmpty ? nil : notes.first!
  }
  @Query(sort: \BibEntryModel.citationKey) private var bibEntries: [BibEntryModel]
  @Environment(\.modelContext) private var modelContext: ModelContext
  @Binding var webView: WKWebView
  @AppStorage(AppStorageKeys.editorKeymap.rawValue) private var editorKeymap: CodeEditorKeymap =
    .base
  @AppStorage(AppStorageKeys.editorThemeDark.rawValue) private var editorThemeDark:
    CodeEditorTheme = .dracula
  @AppStorage(AppStorageKeys.editorThemeLight.rawValue) private var editorThemeLight:
    CodeEditorTheme = .materialLight
  @AppStorage(AppStorageKeys.lockEditorScrollToPreview.rawValue) private
    var lockEditorScrollToPreview: Bool = false
  @AppStorage(AppStorageKeys.editorSaveMethod.rawValue) private var editorSaveMethod:
    EditorSaveMethod = .onChange
  @AppStorage(AppStorageKeys.embeddedCslFile.rawValue) private var cslFile: EmbeddedCslFileSwift =
    .apa
  @AppStorage(AppStorageKeys.theme.rawValue) private var flusterTheme: FlusterTheme = .fluster
  @AppStorage(AppStorageKeys.includeEmojiSnippets.rawValue) private var includeEmojiSnippets: Bool =
    true
  @AppStorage(AppStorageKeys.storePlainText.rawValue) private var storePlainText: Bool = true
  @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) var codeBlockThemeDark:
    SupportedCodeBlockTheme = .dracula
  @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) var codeBlockThemeLight:
    SupportedCodeBlockTheme = .monokaiExtendedLight
  @AppStorage(AppStorageKeys.webviewFontScale.rawValue) var webviewFontScale: Double = 1
  @AppStorage(AppStorageKeys.webviewMathFontScale.rawValue) var webviewMathFontScale: Double = 1
  /// Experimental: with the Vim keymap, notes are edited in the Ghostty/Helix ConundrumEditor,
  /// next to the standalone preview, instead of the split-view webview.
  @AppStorage(AppStorageKeys.useGhosttyEditor.rawValue) private var useGhosttyEditor: Bool = false
  @AppStorage(AppStorageKeys.editorShowLineNumbers.rawValue) private var editorShowLineNumbers:
    Bool = true
  @AppStorage(AppStorageKeys.editorPreviewInterval.rawValue) private var previewInterval: Double =
    150
  /// When the last throttled parse started (ConundrumEditor only).
  @State private var lastPreviewParse: ContinuousClock.Instant?

  /// Which editor is showing. Kept in state and re-read from `UserDefaults` whenever any setting
  /// changes, wherever it was changed (the settings page, another window), so switching between the
  /// webview and Helix never depends on this view happening to be redrawn.
  @State private var usesHelixEditor: Bool = MdxEditorWebview.readUsesHelixEditor()
  /// The editor settings last pushed to the webview editor.
  @State private var syncedWebviewSettings: WebviewEditorSettings? = nil

  private static func readUsesHelixEditor() -> Bool {
    let defaults = UserDefaults.standard
    return defaults.bool(forKey: AppStorageKeys.useGhosttyEditor.rawValue)
      && defaults.string(forKey: AppStorageKeys.editorKeymap.rawValue)
        == CodeEditorKeymap.vim.rawValue
  }

  /// The settings the webview editor needs pushed to it when they change.
  private struct WebviewEditorSettings: Equatable {
    let keymap: CodeEditorKeymap
    let saveMethod: EditorSaveMethod
    let lockScroll: Bool
  }

  /// Brings the view up to date with the stored settings: which editor shows, and the webview
  /// editor's keymap, save method and scroll lock.
  private func syncEditorSettings() {
    let helix = Self.readUsesHelixEditor()
    if helix != usesHelixEditor {
      usesHelixEditor = helix
      // The webview editor reloads when it comes back and reads every setting then.
      syncedWebviewSettings = nil
      return
    }
    guard !helix else { return }
    let current = WebviewEditorSettings(
      keymap: editorKeymap, saveMethod: editorSaveMethod, lockScroll: lockEditorScrollToPreview)
    guard let previous = syncedWebviewSettings else {
      syncedWebviewSettings = current
      return
    }
    guard current != previous else { return }
    syncedWebviewSettings = current
    Task {
      if current.keymap != previous.keymap {
        try? await setCodeEditorKeymap(editorKeymap: current.keymap)
      }
      if current.saveMethod != previous.saveMethod {
        try? await setEditorSaveMethod(saveMethod: current.saveMethod)
      }
      if current.lockScroll != previous.lockScroll {
        try? await setLockEditorScrollToPreview(lock: current.lockScroll)
      }
    }
  }

  /// The note's body, for ConundrumEditor. Writes go through the same path as the webview editor's
  /// change events.
  private var noteBody: Binding<String> {
    Binding(
      get: { editingNote?.markdown.body ?? "" },
      set: { newValue in
        if let en = editingNote {
          handleEditorChange(event: EditorChangeEvent(note_id: en.id, content: newValue))
        }
      }
    )
  }

  init(editingNoteId: String?, webView: Binding<WKWebView>) {
    self.editingNoteId = editingNoteId
    self._webView = webView
    if let _id = editingNoteId {
      let predicate = #Predicate<NoteModel> { $0.id == _id }
      _notes = Query(filter: predicate)
    } else {
      _notes = Query(
        filter: #Predicate<NoteModel> { note in
          false
        })
    }
  }

  var body: some View {
    if editingNoteId == nil {
      NoNoteSelectedView()
    } else {
      noteEditor
      .renderingDiagnosticsPanel(noteId: editingNoteId, noteBody: editingNote?.markdown.body)
      .confirmationDialog(
        "Delete this note", isPresented: $showDeleteConfirmation, titleVisibility: .visible,
        actions: {
          Button(
            action: {
              if let en = editingNote {
                modelContext.delete(en)
                AppState.shared.setEditingNoteId(editingNoteId: nil)
              }
            },
            label: {
              Label(
                title: {
                  Text("Delete")
                },
                icon: {
                  Image(systemName: "trash")
                })
            })
        }
      )
      .toolbar {
        // Records into this note; the controls while recording float at the bottom of the window.
        ToolbarItem(placement: .primaryAction) {
          AudioRecordButton()
        }
        ToolbarItem(
          placement: .destructiveAction,
          content: {
            Button(
              role: .destructive,
              action: {
                showDeleteConfirmation.toggle()
              },
              label: {
                Label(
                  title: {
                    Text("Delete")
                  },
                  icon: {
                    Image(systemName: "trash")
                  }
                )
              }
            )
          })
        ToolbarItem(
          placement: .primaryAction,
          content: {
            Button(
              action: {
                if let en = editingNote {
                  en.bookmarked = !en.bookmarked
                }
              },
              label: {
                Label(
                  title: {
                    Text("Bookmark")
                  },
                  icon: {
                    if let en = editingNote, en.bookmarked {
                      Image(systemName: "bookmark.fill")
                        .foregroundStyle(.primary)
                    } else {
                      Image(systemName: "bookmark")
                    }
                  })
              }
            )
          })
      }
      .task(
        id: editingNote?.markdown._body, priority: .userInitiated,
        {
          // Parse editing note body every time body is changed.
          // Doing things this way will make the task automatically cancellable
          // when the next change event is fired.
          if usesHelixEditor {
            // On-save: every keystroke is still saved; the preview waits for cmd+s.
            if editorSaveMethod == .onSave { return }
            // Helix reports every keystroke: parse at most once per `previewInterval`, and at least
            // that often while typing continues. A newer keystroke cancels this task's wait.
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
          }
          if let en = editingNote {
            do {
              try await en.preParse(
                modelContext: modelContext,
                uiParams: UiParams(
                  darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
                  mathFontScalar: Float(webviewMathFontScale),
                  syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base))
            } catch {
              print("Error here: \(error.localizedDescription)")
              if editorSaveMethod == .onChange {
                self.setEditorError(error: error)
              }
            }
          }
        }
      )
      .onAppear {
        if let en = editingNote {
          en.setLastRead()
          Task {
            try? await en.preParse(
              modelContext: modelContext,
              uiParams: UiParams(
                darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
                mathFontScalar: Float(webviewMathFontScale),
                syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base))
          }
        }
      }
      .onChange(of: editorSaveMethod) { _, newValue in
        // Leaving on-save in Helix: bring the preview up to date.
        if usesHelixEditor && newValue == .onChange { renderHelixPreview() }
        syncEditorSettings()
      }
      // Any setting changed anywhere (settings page, another window): re-read them all.
      .onReceive(
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
          .receive(on: RunLoop.main)
      ) { _ in
        syncEditorSettings()
      }
      .onChange(of: editorKeymap) { syncEditorSettings() }
      .onChange(of: useGhosttyEditor) { syncEditorSettings() }
      .onChange(of: lockEditorScrollToPreview) { syncEditorSettings() }
      .onAppear { syncEditorSettings() }
      .onChange(
        of: editingNote?.id,
        {
          if let en = editingNote {
            en.setLastRead()
          }
        }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
  @ViewBuilder private var noteEditor: some View {
    if usesHelixEditor {
      HSplitView {
        ConundrumEditor(
          text: noteBody, language: .cdrm, syntaxHighlighting: true,
          showLineNumbers: editorShowLineNumbers, vimMode: true,
          helixThemes: HelixThemes(light: editorThemeLight, dark: editorThemeDark)
        )
        // A new Helix session per note, so undo history never crosses notes.
        .id(editingNoteId)
        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
        .background {
          // cmd+s re-renders the preview (what "save" means in on-save mode; the note itself is
          // saved on every keystroke). Invisible: it only carries the shortcut.
          Button("Render Preview") { renderHelixPreview() }
            .keyboardShortcut("s", modifiers: .command)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        MdxContentWebview(editingNoteId: editingNoteId, showsToolbar: false, followsEditor: true)
          // A citation's PDF replaces the preview, so the note stays editable beside it.
          .pdfViewerHost(layouts: [.preview], canExpand: true)
          .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
      }
      // Expanded, the PDF covers the editor too. Helix stays alive underneath.
      .pdfViewerHost(layouts: [.fullWidth], canExpand: true)
      // Quotes from a PDF. Helix can't report its cursor, so they go at the end of the note.
      .acceptsNoteInsertions(noteId: editingNoteId, placement: .end) { text in
        if let en = editingNote {
          handleEditorChange(
            event: EditorChangeEvent(
              note_id: en.id, content: NoteInsertionCenter.appending(text, to: en.markdown.body)))
        }
      }
      .id("helix")
    } else {
      WebViewContainerView(
        implementation: WebviewImplementation.mdxEditor,
        editingNoteId: editingNoteId,
        webview: $webView,
        url: URL.embeddedFlusterUrl(folder: "splitview_mdx_editor_mac", fileName: "index_mac.html"),
        messageHandlerKeys: [
          MdxPreviewWebviewActions.onTagClick.rawValue,
          MdxPreviewWebviewActions.requestNoteData.rawValue,
          SplitviewEditorWebviewActions.onEditorChange.rawValue,
          SplitviewEditorWebviewActions.setWebviewLoaded.rawValue,
          SplitviewEditorWebviewActions.requestSplitviewEditorData.rawValue,
          SplitviewEditorWebviewActions.manualSaveRequest.rawValue
        ],
        messageHandler: messageHandler,
        onLoad: onWebviewLoad,
        mathjaxFontUrl: "/splitview_mdx_editor_mac"
      )
      // The webview holds both the editor and the preview, so a citation's PDF replaces all of it.
      // The webview stays loaded underneath, keeping unsaved edits.
      .pdfViewerHost()
      // Quotes from a PDF go in at the editor's cursor.
      .acceptsNoteInsertions(noteId: editingNoteId, placement: .cursor) { text in
        webView.evaluateJavaScript(NoteInsertionCenter.webviewInsertScript(text))
      }
    }
  }

  func onWebviewLoad() async {
  }

  /// Re-renders the preview from the note's current body. The Helix editor's cmd+s.
  private func renderHelixPreview() {
    guard let en = editingNote else { return }
    lastPreviewParse = .now
    Task {
      do {
        try await en.preParse(
          modelContext: modelContext,
          uiParams: UiParams(
            darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
            mathFontScalar: Float(webviewMathFontScale),
            syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base))
      } catch {
        print("Error rendering preview: \(error.localizedDescription)")
      }
    }
  }
  public func setEditorError(error: any Error) {
    // Errors are shown by the webview editor; ConundrumEditor has nowhere to show them yet.
    if usesHelixEditor { return }
    if let conundrumErrorVariant = error as? ConundrumErrorVariant {
      print("Found one of them shits...")
      if let cError = conundrumErrorVariant.toConundrumError() {
        Task {
          do {
            try await ConundrumState.setConundrumError(
              error: cError, eval: webView.evaluateJavaScript)
          } catch {
            print("Error setting error: \(error.localizedDescription)")
          }
        }
      }
    }
  }
  public func setEditorSaveMethod(saveMethod: EditorSaveMethod) async throws {
    try await EditorState.setEditorSaveMethod(
      saveMethod: saveMethod, eval: webView.evaluateJavaScript)
  }
  public func messageHandler(_ handlerKey: String, _ messageBody: Any) {
    switch handlerKey {
      case SplitviewEditorWebviewActions.onEditorChange.rawValue:
        if let jsonData = (messageBody as! String).data(using: .utf8) {
          do {
            let decoder = JSONDecoder()
            let event = try decoder.decode(EditorChangeEvent.self, from: jsonData)
            handleEditorChange(event: event)
          } catch {
            print("Failed to decode editor update: \(error)")
          }
        }
      case SplitviewEditorWebviewActions.requestSplitviewEditorData.rawValue:
        Task(priority: .userInitiated) {
          await onWebviewLoad()
        }
      case MdxPreviewWebviewActions.requestNoteData.rawValue:
        Task(priority: .high) {
          await self.onWebviewLoad()
        }
      case SplitviewEditorWebviewActions.requestParsedMdxContent.rawValue:
        Task(priority: .high) {
          await self.onWebviewLoad()
        }
      case SplitviewEditorWebviewActions.manualSaveRequest.rawValue:
        Task(priority: .userInitiated) {
          await self.handleManualSaveRequest(messageBody: messageBody as! String)
        }
      default:
        return
    }
  }

  func handleManualSaveRequest(messageBody: String) async {
    if let jsonData = messageBody.data(using: .utf8) {
      do {
        if let en = editingNote {
          let decoder = JSONDecoder()
          let event = try decoder.decode(ManualSaveRequestEvent.self, from: jsonData)
          if event.note_id == en.id {
            en.markdown.body = event.current_note_content
            try await en.preParse(
              modelContext: modelContext,
              uiParams: UiParams(
                darkMode: colorScheme == .dark,
                fontScalar: Float(webviewFontScale),
                mathFontScalar: Float(webviewMathFontScale),
                syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight,
                assetBaseUrl: FlusterAssetURL.base)
            )
              var idx: UInt32 = 0
              let citations = en.citations.compactMap { cit in
                  idx += 1;
                  return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
            }
            try await EditorState.setParsedMdxContent(
              parsedMdxContent: en.markdown.preParsedBody ?? "",
              citations: citations,
              eval: webView.evaluateJavaScript)
          } else {
            print("Broken state: Found mismatched note id's")
          }
        }
      } catch {
        print("Failed to decode editor update: \(error)")
        self.setEditorError(error: error)
      }
    }
  }

  public func handleEditorChange(event: EditorChangeEvent) {
    // Don't worry about actually parsing the data. That's all
    // being handled by async tasks managed by SwiftUI for better
    // cancellation management, since it's running onChange.
    if let en = editingNote, en.id == event.note_id {
      let shouldSendModified = event.content != en.markdown.body
      en.markdown.body = event.content
      if shouldSendModified {
        en.setLastRead(setModified: true)
      }
    }
  }

  func setSnippetProps() async throws {
    try await EditorState.setSnippetProps(
      payload: SetSnippetPropsPayload(
        snippetProps: SnippetState(includeEmojiSnippets: includeEmojiSnippets)),
      eval: webView.evaluateJavaScript)
  }
}

#Preview {
  MdxEditorWebview(
    editingNoteId: nil,
    webView: .constant(
      WKWebView(
        frame: .zero, configuration: getWebViewConfig())
    ))
}
