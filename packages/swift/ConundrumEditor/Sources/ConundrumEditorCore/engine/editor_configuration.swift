//
//  editor_configuration.swift
//  ConundrumEditor
//

public struct EditorConfiguration: Hashable, Sendable {
  public var language: ConundrumEditorLanguage
  /// When `false` no grammar is loaded at all, and the text renders in the terminal's default colour.
  public var syntaxHighlighting: Bool
  public var showLineNumbers: Bool
  /// Display width of a tab character, in cells.
  public var tabWidth: Int
  /// What the Tab key inserts.
  public var indentUnit: String
  public var theme: EditorTheme

  public init(
    language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool = true,
    showLineNumbers: Bool = true,
    tabWidth: Int = 4,
    indentUnit: String = "  ",
    theme: EditorTheme = .terminalPalette
  ) {
    self.language = language
    self.syntaxHighlighting = syntaxHighlighting
    self.showLineNumbers = showLineNumbers
    self.tabWidth = max(tabWidth, 1)
    self.indentUnit = indentUnit
    self.theme = theme
  }
}
