//
//  webview_container.swift
//  Fluster
//
//  Created by Andrew on 1/20/26.
//

import ConundrumSwift
import FlusterAI
import FlusterData
import FlusterSwift
import FlusterWebviewClients
import FoundationModels
import SwiftData
import SwiftUI
import WebKit

func getWebViewConfig() -> WKWebViewConfiguration {
  let config = WebContextManager.createSharedConfiguration()
  config.setURLSchemeHandler(WasmSchemeHandler(), forURLScheme: "app")
  // Library images and recordings (`<Image src="my-diagram" />`).
  config.setURLSchemeHandler(FlusterAssetSchemeHandler(), forURLScheme: FlusterAssetURL.scheme)
  config.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
  config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
  return config
}

struct WebViewContainer: NSViewRepresentable {
  let parent: WebViewContainerView
  @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) private var codeBlockThemeDark:
    SupportedCodeBlockTheme = .dracula
  @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) private var codeBlockThemeLight:
    SupportedCodeBlockTheme = .gruvboxLight
  @Binding var webView: WKWebView
  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @AppStorage(AppStorageKeys.userPreferredName.rawValue) private var userPreferedName: String = ""
  @Environment(\.modelContext) private var modelContext
  let url: URL
  var messageHandlerKeys: [String]
  var messageHandler: ((String, Any) -> Void)?
  var onLoad: (@Sendable () async -> Void)?

  typealias ViewType = WKWebView
  func makeNSView(context: Context) -> WKWebView { makeWebView(context: context) }
  func updateNSView(_ nsView: WKWebView, context: Context) {
  }

  private func makeWebView(context: Context) -> WKWebView {
    webView.isHidden = true
    webView.setValue(false, forKey: "drawsBackground")
    webView.underPageBackgroundColor = .clear
    webView.wantsLayer = true
    webView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    if colorScheme == .dark {
      addDarkModeScript(controller: webView.configuration.userContentController)
    }
    var all_keys = [
      WebviewContainerEvents.reduxStateLoaded.rawValue,
      AiStateEvents.sendGeneralAiRequestPhase2.rawValue,
      NoteDetailEvents.sendGenerateSummaryRequest.rawValue,
      ConundrumStateActions.parseConundrumContent.rawValue
    ]
    for mk in messageHandlerKeys {
      all_keys.append(mk)
    }
    addContentControllerList(
      items: all_keys,
      controller: webView.configuration.userContentController,
      coordinator: context.coordinator
    )

    DispatchQueue.main.async {
      if let scrollView = webView.enclosingScrollView {
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.showContextHelp(false)
      }
    }
    webView.navigationDelegate = context.coordinator

    webView.isInspectable = true
    let source = """
      document.body?.classList.add("\(WebviewEnvironment.macOS.rawValue)")
      """
    let webviewEnvironmentScript = WKUserScript(
      source: source,
      injectionTime: .atDocumentEnd,
      forMainFrameOnly: true
    )
    webView.configuration.userContentController.addUserScript(webviewEnvironmentScript)

    let request = URLRequest(url: url)
    webView.load(request)
    return webView
  }

  func addDarkModeScript(controller: WKUserContentController) {
    let source = """
      document.body?.classList.add("dark")
      """

    // 2. Create the script to run at the very start (atDocumentStart)
    let userScript = WKUserScript(
      source: source,
      injectionTime: .atDocumentEnd,
      forMainFrameOnly: true
    )
    controller.addUserScript(userScript)
  }

  func handleNoteSummaryCreation(msg: String) {
    do {
      if let en = self.parent.editingNote {
        if let jsonData = msg.data(using: .utf8) {
          let decoder = JSONDecoder()
          let event = try decoder.decode(GenerateNoteSummaryRequest.self, from: jsonData)
          if event.note_id == en.id {
            Task {
              let res = try await FlusterAI.generateNoteSummary(
                focusedNote: en, details: AIUserDetails(preferred_name: userPreferedName))
              print("Res: \(res)")
              if res.success {
                en.frontMatter.applyAIGeneratedSummary(
                  content: res.res,
                  generationMethod: NoteSummaryGenerationMethod.fromSummaryGenerationMethod(
                    event.generation_method))
                if let summaryState = en.frontMatter.summary?.toSummaryState() {
                  Task {
                    do {
                      try await NoteDetailState.setNoteSummary(
                        payload: summaryState, eval: webView.evaluateJavaScript)
                    } catch {
                      print("Error: \(error.localizedDescription)")
                    }
                  }
                }
              }
            }
          }
        }
      }
    } catch {
      print("Error: \(error.localizedDescription)")
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let parent: WebViewContainer
    init(_ parent: WebViewContainer) {
      self.parent = parent
    }

    func handleConundrumParse(req: ParseConundrumContentRequest) async throws {
      let res = try await runConundrum(
        options: ParseConundrumOptions(
          noteId: self.parent.parent.editingNote?.id, content: req.content, modifiers: [],
          hideComponents: [],
          uiParams: UiParams(
            darkMode: parent.colorScheme == .dark, fontScalar: 1, mathFontScalar: 1.2,
            syntaxTheme: parent.colorScheme == .dark
              ? parent.codeBlockThemeDark : parent.codeBlockThemeLight), target: .html,
          trusted: true))
      try await self.parent.webView.evaluateJavaScript(
        """
        const em = document.getElementById(\(req.DOMId.toQuotedJavascriptString()));
        if (em) {
           em.innerHTML = \(res.content.toQuotedJavascriptString())
        } else {
           console.error("Could not find the requested element. Cannot append Conundrum content.")
        }
        """)
    }

    // 2. This function catches the JS "postMessage"
    func userContentController(
      _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      switch message.name {
        case WebviewContainerEvents.reduxStateLoaded.rawValue:
          Task(priority: .high) {
            await self.parent.parent.handleInitialState()
            if let onLoad = parent.onLoad {
              await onLoad()
            }
          }
        case ConundrumStateActions.parseConundrumContent.rawValue:
          if let jsonData = (message.body as! String).data(using: .utf8) {
            do {
              let decoder = JSONDecoder()
              let data = try decoder.decode(ParseConundrumContentRequest.self, from: jsonData)
              Task {
                try await self.handleConundrumParse(req: data)
              }
            } catch {
              print("Failed to decode editor update: \(error)")
            }
          }
        case NoteDetailEvents.sendGenerateSummaryRequest.rawValue:
          self.parent.handleNoteSummaryCreation(msg: message.body as! String)
      case MdxPreviewWebviewActions.onTagClick.rawValue:
          let fetchDescriptor = FetchDescriptor<TagModel>(
            sortBy: [
              SortDescriptor(\TagModel.lastAccess, order: .reverse)
            ],
          )

          do {
            let allTags = try parent.modelContext.fetch(fetchDescriptor)
            print("All Tags: \(allTags.count)")
            let foundTag = allTags.first(where: { t in
              t.value == message.body as! String
            })
            if foundTag != nil {
              AppState.shared.commandPaletteNavigate(to: .searchByTag(foundTag!))
            }
          } catch {
            print("Error: \(error.localizedDescription)")
          }

        default:
          print("Default reached", message.name)
      }

      if let messageHandler = parent.messageHandler {
        for handler in parent.messageHandlerKeys {
          if message.name == handler {
            messageHandler(handler, message.body)
          }
        }
      } else {
        print("No message handler found.")
        return
      }
    }
    func webView(
      _ webView: WKWebView,
      decidePolicyFor navigationAction: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      // Check if the navigation was triggered by a user clicking a link
      if navigationAction.navigationType == .linkActivated {
        if let url = navigationAction.request.url {
          // A citation's linked PDF opens in Fluster's PDF viewer.
          if MainActor.assumeIsolated({ PdfViewerState.shared.open(url: url) || AudioPlayer.shared.open(url: url) }) {
            decisionHandler(.cancel)
            return
          }
          // Open the URL in the system default browser
          NSWorkspace.shared.open(url)

          // Cancel the navigation within the webview
          decisionHandler(.cancel)
          return
        }
      }

      // Allow other types of navigation (like the initial load)
      decisionHandler(.allow)
    }
    func webView(
      _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      print("Navigation failed early: \(error.localizedDescription)")
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      print("Web content loaded...")
      // Removing this in favor of redux based approach.
      // This will break if all webviews don't use the same
      // Redux container.
      //      if let onLoad = parent.onLoad {
      //        Task(priority: .high) {
      //          await onLoad()
      //        }
      //      }
      parent.webView.isHidden = false
    }
  }
}

struct WebViewContainerView: View {
  let implementation: WebviewImplementation
  @EnvironmentObject private var appState: AppState
  @Environment(\.modelContext) private var modelContext: ModelContext

  @Query(sort: \BibEntryModel.citationKey) private var bibEntries: [BibEntryModel]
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
  @AppStorage(AppStorageKeys.storePlainText.rawValue) private var storePlainText: Bool = true
  @AppStorage(AppStorageKeys.includeEmojiSnippets.rawValue) private var includeEmojiSnippets: Bool =
    true
  @Environment(\.colorScheme) private var colorScheme: ColorScheme
  @AppStorage(AppStorageKeys.codeBlockThemeDark.rawValue) var codeBlockThemeDark:
    SupportedCodeBlockTheme = .dracula
  @AppStorage(AppStorageKeys.codeBlockThemeLight.rawValue) var codeBlockThemeLight:
    SupportedCodeBlockTheme = .monokaiExtendedLight
  @AppStorage(AppStorageKeys.webviewFontScale.rawValue) var webviewFontScale: Double = 1
  @AppStorage(AppStorageKeys.webviewMathFontScale.rawValue) var webviewMathFontScale: Double = 1.2
  @AppStorage(AppStorageKeys.showEquationLabels.rawValue) var showEquationLabels:
    EquationNumberingStrategy = .all

  @Binding var webview: WKWebView
  public let url: URL
  public let messageHandlerKeys: [String]
  public let messageHandler: ((String, Any) -> Void)?
  public let onLoad: (@Sendable () async -> Void)?
  public let mathjaxFontUrl: String
  /// True for a preview shown next to an editor that writes the note directly (ConundrumEditor).
  /// That editor re-parses the note itself on every change, so this view only forwards each new
  /// parse to the webview, whatever the save method: there is no separate save step to wait for.
  public let followsExternalEditor: Bool

  @Query private var notes: [NoteModel]

  var editingNote: NoteModel? {
    notes.isEmpty ? nil : notes.first!
  }

  @State private var show: Bool = false
  @AppStorage(AppStorageKeys.theme.rawValue) private var theme: FlusterTheme = .fluster

  init(
    implementation: WebviewImplementation,
    editingNoteId: String?,
    webview: Binding<WKWebView>,
    url: URL,
    messageHandlerKeys: [String],
    messageHandler: ((String, Any) -> Void)?,
    onLoad: (@Sendable () async -> Void)?,
    mathjaxFontUrl: String,
    followsExternalEditor: Bool = false,
  ) {
    self.implementation = implementation
    self.mathjaxFontUrl = mathjaxFontUrl
    self.followsExternalEditor = followsExternalEditor
    self._webview = webview
    self.url = url
    self.messageHandlerKeys = messageHandlerKeys
    self.messageHandler = messageHandler
    self.onLoad = onLoad
    if let _editingNoteId = editingNoteId {
      var descriptor = FetchDescriptor(
        predicate: #Predicate<NoteModel> { note in
          note.id == _editingNoteId
        }
      )
      descriptor.fetchLimit = 1
      self._notes = Query(
        descriptor
      )
    } else {
      self._notes = Query(
        FetchDescriptor(
          predicate: #Predicate<NoteModel> { _ in
            false
          }
        ))
    }
    if mathjaxFontUrl == "/dictionary_webview_mac" {
      self.show = true
    }
  }

  var body: some View {
    ZStack {
      WebViewContainer(
        parent: self,
        webView: $webview,
        url: url,
        messageHandlerKeys: messageHandlerKeys,
        messageHandler: messageHandler,
        onLoad: onLoadHandler
      )
      if !show {
        ProgressView("Loading...")
          .tint(Color.accent)
          .foregroundStyle(.foreground)
          .progressViewStyle(.circular)
      }
    }
    .task(priority: .high) {
      await handleInitialState()
    }
    // WITH_WIFI: Figure out how to move this back to a background thread _immediately._ It's causing a memory issue right now but that's crucial for performance, as the plain text results are only useful for search related features.
    .task(id: editingNote?.markdown._body, priority: .low) {
      if followsExternalEditor {
        // Next to ConundrumEditor this would run on every keystroke and compete with the preview's
        // parse. It's only for search, so wait until typing stops.
        do {
          try await Task.sleep(for: .seconds(1))
        } catch {
          return
        }
      }
      if let en = editingNote, storePlainText {
        do {
          try await en.markdown.parsePlainText(
            noteId: en.id,
            uiParams: UiParams(
              darkMode: colorScheme == .dark,
              fontScalar: Float(webviewFontScale),
              mathFontScalar: Float(webviewMathFontScale),
              syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight)
          )
        } catch {
          print("Error parsing plain text: \(error.localizedDescription)")
        }
      }
    }
    .onChange(
      of: editingNote?.id,
      {
        Task(priority: .high) {
          await handleInitialState()
        }
      }
    )
    .onChange(
      of: editingNote?.markdown.preParsedBody,
      {
        if followsExternalEditor {
          sendParsedContent()
        } else if editorSaveMethod == .onChange {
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
          if let en = self.editingNote {
            do {
              try await en.preParse(modelContext: modelContext, uiParams: self.getUiParams())
            } catch {
              print("Error: \(error.localizedDescription)")
            }
          }
          await setColorScheme(colorScheme: colorScheme)
        }
      }
    )
    .scrollBounceBehavior(.basedOnSize, axes: [])
  }
  func getUiParams() -> UiParams {
    UiParams(
      darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
      mathFontScalar: Float(webviewMathFontScale),
      syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight)
  }
  public func handleInitialState() async {
    if let en = editingNote {
      Task {
        do {
          try await en.preParseIfEdited(
            modelContext: modelContext,
            uiParams: self.getUiParams())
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
              saveMethod: editorSaveMethod,
            ),
            containerPayload: WebviewContainerSharedInitialState(
              environment: WebviewEnvironment.macOS,
              dark_mode: colorScheme == .dark,
              implementation: self.implementation,
              fluster_theme: flusterTheme
            ),
            mathPayload: InitialMathState(
              mathjax_font_url: mathjaxFontUrl, hide_equation_labels: showEquationLabels),
            aiPayload: AiInitialStatePayload(
              foundation_model_access: .unknownStatus
            ),
            eval: self.webview.evaluateJavaScript
          )
        } catch {
          print("Error initializing Mdx Editor Webview: \(error.localizedDescription)")
        }
      }
    }
  }
  func onLoadHandler() async {
    await handleInitialState()
    if let additionalOnLoad = onLoad {
      await additionalOnLoad()
    }
    show = true
  }
  func runJavascript(_ js: String) async throws {
    do {
      try await webview.evaluateJavaScript(js)
    } catch {
      print("Error evaluating javascript: \(error.localizedDescription)")
    }
  }
  func setColorScheme(colorScheme: ColorScheme) async {
    do {
      try await EditorState.setDarkMode(colorScheme: colorScheme, eval: webview.evaluateJavaScript)
    } catch {
      print("Error: \(error.localizedDescription)")
    }
  }
  func updateParsedEditorValue() {
    if let en = editingNote {
      Task(priority: .high) {
        try? await en.preParseIfEdited(
          modelContext: modelContext,
          uiParams: UiParams(
            darkMode: colorScheme == .dark, fontScalar: Float(webviewFontScale),
            mathFontScalar: Float(webviewMathFontScale),
            syntaxTheme: colorScheme == .dark ? codeBlockThemeDark : codeBlockThemeLight)
        )
        var idx: UInt32 = 0
        let citations: [EditorCitation] = en.citations.compactMap { cit in
          idx += 1
          return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
        }
        try? await EditorState.setParsedMdxContent(
          parsedMdxContent: en.markdown.preParsedBody ?? "",
          citations: citations,
          eval: webview.evaluateJavaScript)
      }
    }
  }

  /// Sends the note's current parsed content to the webview, without parsing again.
  func sendParsedContent() {
    guard let en = editingNote, let parsed = en.markdown.preParsedBody else { return }
    var idx: UInt32 = 0
    let citations: [EditorCitation] = en.citations.compactMap { cit in
      idx += 1
      return cit.toEditorCitation(activeCslFile: cslFile, idx: idx)
    }
    Task(priority: .high) {
      try? await EditorState.setParsedMdxContent(
        parsedMdxContent: parsed,
        citations: citations,
        eval: webview.evaluateJavaScript)
    }
  }

  func setEditorThemeDark(editorTheme: CodeEditorTheme) async throws {
    try await EditorState.setEditorThemeDark(
      payload: SetEditorThemeDarkPayload(theme_dark: editorTheme),
      eval: self.webview.evaluateJavaScript
    )
  }
  func setEditorThemeLight(editorTheme: CodeEditorTheme) async throws {
    try await EditorState.setEditorThemeLight(
      payload: SetEditorThemeLightPayload(theme_light: editorTheme),
      eval: self.webview.evaluateJavaScript
    )
  }
}
