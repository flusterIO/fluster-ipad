//
//  File.swift
//  FlusterSwift
//
//  Created by Andrew on 3/12/26.
//

import ConundrumSwift
import FlusterData
import FoundationModels
import FlusterAI
import FlusterData
import SwiftData
import SwiftUI
import WebKit

#if os(iOS)
  public struct IosWebviewContainer: View {
      let srcUrl: String
    let implementation: WebviewImplementation
    let uiParamsProvider = UIParamsProvider()
    @Environment(\.modelContext) private var modelContext: ModelContext

    @Query(sort: \BibEntryModel.citationKey) private var bibEntries: [BibEntryModel]
      @AppStorage(AppStorageKeys.showEquationLabels.rawValue) private var equationNumberingStrategy: EquationNumberingStrategy = .all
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
    @AppStorage(AppStorageKeys.includeEmojiSnippets.rawValue) private var includeEmojiSnippets:
      Bool =
        true
    @Binding public var editingNote: NoteModel?
    @Binding var webView: WKWebView
    public let url: URL
    public let messageHandlerKeys: [String]
    public let messageHandler: ((String, Any) -> Void)?
    public let onLoad: (@Sendable () async -> Void)?
    @AppStorage(AppStorageKeys.theme.rawValue) private var theme: FlusterTheme = .fluster
    @Environment(\.colorScheme) private var colorScheme: ColorScheme
    @Binding public var show: Bool
    @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) private var codeBlockThemeDark:
      SupportedCodeBlockTheme = .dracula
    @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) private var codeBlockThemeLight:
      SupportedCodeBlockTheme = .monokaiExtendedLight
    @AppStorage(AppStorageKeys.webviewFontScale.rawValue) private var webviewFontScale: Double = 1
    @AppStorage(AppStorageKeys.webviewMathFontScale.rawValue) private var webviewMathFontScale:
      Double = 1.2
    /// The settings last sent to the webview. Settings changed on another tab (the Settings
    /// page) don't trigger this view's `onChange` handlers, since it isn't on screen then, so
    /// they're compared against this when it comes back.
    @State private var syncedSettings: String?

    /// Every setting the editor or the preview depends on.
    private var currentSettings: String {
      [
        editorKeymap.rawValue, editorThemeDark.rawValue, editorThemeLight.rawValue,
        String(lockEditorScrollToPreview), editorSaveMethod.rawValue, cslFile.rawValue,
        flusterTheme.rawValue, String(includeEmojiSnippets), equationNumberingStrategy.rawValue,
        codeBlockThemeDark.rawValue, codeBlockThemeLight.rawValue, String(webviewFontScale),
        String(webviewMathFontScale), colorScheme == .dark ? "dark" : "light"
      ].joined(separator: "|")
    }

    public init(
      implementation: WebviewImplementation,
      editingNote: Binding<NoteModel?>,
      webView: Binding<WKWebView>,
      show: Binding<Bool>,
      url: URL,
      messageHandlerKeys: [String],
      messageHandler: ((String, Any) -> Void)?,
      onLoad: (@Sendable () async -> Void)?,
      srcUrl: String
    ) {
      self.implementation = implementation
      self._editingNote = editingNote
      self._webView = webView
      self._show = show
      self.url = url
      self.messageHandlerKeys = messageHandlerKeys
      self.messageHandler = messageHandler
      self.onLoad = onLoad
        self.srcUrl = srcUrl
    }

    private var baseContent: some View {
      WebviewContainer(
        parent: self,
        webView: $webView,
        show: $show,
        url: url,
        messageHandlerKeys: messageHandlerKeys,
        messageHandler: messageHandler,
        onLoad: onLoadWrapper
      )
      .onChange(
        of: editingNote?.id,
        {
          Task(priority: .high) {
            await handleInitialState()
          }
        }
      )
      .onChange(
        of: editorKeymap,
        {
          Task(priority: .high) {
            try? await EditorState.setEditorKeymap(
              keymap: editorKeymap, eval: webView.evaluateJavaScript)
          }
        }
      )
      .onChange(
        of: editingNote?.markdown.preParsedBody,
        {
          if editorSaveMethod == .onChange {
            updateParsedEditorValue()
          }
        }
      )
      .onChange(
        of: editorThemeDark,
        {
          do {
            Task(
              priority: .high,
              operation: {
                try await self.setEditorThemeDark(editorTheme: editorThemeDark)
              })
          }
        }
      )
      .onChange(
        of: editorThemeLight,
        {
          do {
            Task(
              priority: .high,
              operation: {
                try await self.setEditorThemeLight(editorTheme: editorThemeLight)
              })
          }
        }
      )
      .onChange(
        of: colorScheme,
        {
          Task {
            await setColorScheme(colorScheme: colorScheme)
          }
        }
      )
    }
    public var body: some View {
      baseContent
      .onAppear {
        // Catch up on settings changed while this view was off screen: resend the whole
        // editor state and re-parse the note, so the editor and the preview both update.
        if show, let synced = syncedSettings, synced != currentSettings {
          Task(priority: .high) {
            await handleInitialState()
          }
        }
      }
      .onChange(of: flusterTheme) {
        Task(priority: .high) {
          try? await EditorState.setFlusterTheme(
            theme: flusterTheme, eval: webView.evaluateJavaScript)
        }
      }
      .onChange(of: lockEditorScrollToPreview) {
        Task(priority: .high) {
          try? await EditorState.setLockEditorScrollToPreview(
            payload: SetLockEditorScrollToPreviewPayload(
              lock_editor_scroll_to_preview: lockEditorScrollToPreview),
            eval: webView.evaluateJavaScript)
        }
      }
      .onChange(of: editorSaveMethod) {
        Task(priority: .high) {
          try? await EditorState.setEditorSaveMethod(
            saveMethod: editorSaveMethod, eval: webView.evaluateJavaScript)
        }
      }
      .onChange(of: includeEmojiSnippets) {
        Task(priority: .high) {
          try? await EditorState.setSnippetProps(
            payload: SetSnippetPropsPayload(
              snippetProps: SnippetState(includeEmojiSnippets: includeEmojiSnippets)),
            eval: webView.evaluateJavaScript)
        }
      }
      .onChange(of: cslFile) {
        // Citation formatting depends on the CSL file, so re-send the citations.
        updateParsedEditorValue()
      }
      .onChange(of: equationNumberingStrategy) {
        // No dedicated action exists for this setting, so re-send the full state.
        Task(priority: .high) {
          await handleInitialState()
        }
      }
    }
    func setColorScheme(colorScheme: ColorScheme) async {
      try? await EditorState.setDarkMode(colorScheme: colorScheme, eval: webView.evaluateJavaScript)
    }
    func updateParsedEditorValue() {
      if let en = editingNote {
        Task(priority: .high) {
            try? await en.preParseIfEdited(modelContext: modelContext, uiParams: uiParamsProvider.toParams(colorScheme: colorScheme))
            var idx: UInt32 = 0
          let citations: [EditorCitation] = en.citations.compactMap { cit in
              idx += 1;
              return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
          }
          try? await EditorState.setParsedMdxContent(
            parsedMdxContent: en.markdown.preParsedBody ?? "", citations: citations,
            eval: webView.evaluateJavaScript)
        }
      }
    }

    func setEditorThemeDark(editorTheme: CodeEditorTheme) async throws {
      try await EditorState.setEditorThemeDark(
        payload: SetEditorThemeDarkPayload(theme_dark: editorTheme),
        eval: self.webView.evaluateJavaScript
      )
    }
    func setEditorThemeLight(editorTheme: CodeEditorTheme) async throws {
      try await EditorState.setEditorThemeLight(
        payload: SetEditorThemeLightPayload(theme_light: editorTheme),
        eval: self.webView.evaluateJavaScript
      )
    }
    public func handleInitialState() async {
      syncedSettings = currentSettings
      if let en = editingNote {
        Task(priority: .high) {
          do {
              try await en.preParse(modelContext: modelContext, uiParams: uiParamsProvider.toParams(colorScheme: colorScheme))
              let llm = SystemLanguageModel()
              var idx: UInt32 = 0
              let citations = en.citations.compactMap { cit in
                idx += 1
                return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
              }

            try await EditorState.setInitialEditorState(
              editorPayload: EditorInitialStatePayload(
                note_id: en.id,
                keymap: editorKeymap,
                theme_light: editorThemeLight,
                theme_dark: editorThemeDark,
                allCitationIds: bibEntries.compactMap(\.citationKey),
                citations: citations,
                value: en.markdown.body,
                parsedValue: en.markdown.preParsedBody ?? "",
                haveSetInitialValue: true,
                snippetProps: SnippetState(
                  includeEmojiSnippets: includeEmojiSnippets
                ),
                lockEditorScrollToPreview: lockEditorScrollToPreview,
                saveMethod: editorSaveMethod
              ),
              containerPayload: WebviewContainerSharedInitialState(
                environment: WebviewEnvironment.iPad,
                dark_mode: colorScheme == .dark,
                implementation: self.implementation,
                fluster_theme: flusterTheme
              ),
              mathPayload: InitialMathState(mathjax_font_url: srcUrl, hide_equation_labels: equationNumberingStrategy),
              aiPayload: AiInitialStatePayload(
                foundation_model_access: llm.availability.toReduxRepresentation()
              ),
              eval: self.webView.evaluateJavaScript
            )
          } catch {
            print("Error initializing Mdx Editor Webview: \(error.localizedDescription)")
          }
        }
      }
    }
    func onLoadWrapper() {
      Task(priority: .high) {
        await handleInitialState()
      }
      if let onLoad = self.onLoad {
        Task(priority: .userInitiated) {
          await onLoad()
        }
      }
    }
  }
#endif
