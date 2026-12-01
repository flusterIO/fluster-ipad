//
//  conundrum_editor_language.swift
//  ConundrumEditor
//

/// The file types the editor knows how to parse.
///
/// The raw value is the file extension. New parsable file types are added here, then given a
/// highlighter in `HighlighterFactory`.
public enum ConundrumEditorLanguage: String, CaseIterable, Codable, Hashable, Sendable {
  /// Conundrum notes. No grammar yet: rendered as plain text until the markdown-based grammar lands.
  case cdrm
  /// BibTeX / BibLaTeX bibliography files.
  case bib

  /// Resolves a language from a file extension (with or without the leading dot), case-insensitively.
  public init?(fileExtension: String) {
    var ext = fileExtension.lowercased()
    if ext.hasPrefix(".") { ext.removeFirst() }
    switch ext {
      case "cdrm", "conundrum": self = .cdrm
      case "bib", "bibtex", "biblatex": self = .bib
      default: return nil
    }
  }
}
