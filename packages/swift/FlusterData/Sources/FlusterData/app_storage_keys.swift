//
//  app_storage_keys.swift
//  Fluster
//
//  Created by Andrew on 11/17/25.
//

public enum AppStorageKeys: String {
  case theme,
    editorThemeDark,
    editorThemeLight,
    codeBlockThemeDark,
    codeBlockThemeLight,
    colorScheme,
    editorKeymap,
    tabviewCustomization,
    hasLaunchedPreviously,
    splitViewEditorSplit,
    silenceParsingErrors,
    lockEditorScrollToPreview,
    embeddedCslFile,
    showEquationLabels,

    editorSaveMethod,
    // Snippets
    includeEmojiSnippets,
    defaultNoteView,
    navigationColVisibility,
    /// The notesDirectory is a string that is initially empty. This value must always be checked for it's empty status instead of a null value.
    notesDirectory,
    /// Defaults to true.
    respectGitIgnore,
    // -- UI State --
    noteSidebarSectionOpen,
    flusterSidebarSectionOpen,
    globalSectionOpen,
    desktopWebviewTheme
  /// Store the plain text alongside the markdown text for full text search compatibility
  case storePlainText
  /// A user name used only for the AI to personalize the application.
  case userPreferredName
  /// The global search function selected on the mac, allowing seperate settings if data ever overlaps
  case globalSearchFunctionMac
  /// The global search function selected on the iPad, allowing seperate settings if data ever overlaps
  case globalSearchFunctionIpad
  case noteSummaryGenerationStrategy
  /// deprecated in favor of webviewFontScale.
  case webviewFontSize
  /// `webviewFontSize = (16 * webviewFontScale)px`
  case webviewFontScale
  /// `webviewMathFontSize = (webviewFontScale * webviewMathFontScale)px`
  case webviewMathFontScale
  /// Experimental: edit bibliography entries in the Ghostty-based ConundrumEditor instead of the CodeMirror webview. Defaults to false.
  case useGhosttyEditor
  /// Line-number gutter in ConundrumEditor (built-in editor and Helix). Defaults to true.
  case editorShowLineNumbers
  /// Milliseconds between preview re-renders while typing in ConundrumEditor. Defaults to 150.
  case editorPreviewInterval
  /// macOS: whether the rendering errors panel is open below the note. Defaults to false.
  case showRenderingErrorsPanel
  /// macOS: the rendering errors panel's height in points. Defaults to 200.
  case renderingErrorsPanelHeight
  /// Whether PDF markup (PaperKit drawings, highlights, shapes) is drawn over PDF pages in the
  /// PDF viewer. Defaults to true.
  case pdfShowsMarkup
}
