//
//  editor_theme.swift
//  ConundrumEditor
//

public enum TerminalColor: Hashable, Sendable {
  /// The terminal's default foreground.
  case `default`
  /// An index into the terminal's 256-colour palette. 0–15 are the theme's ANSI colours.
  case palette(UInt8)
  case rgb(UInt8, UInt8, UInt8)
}

public struct TextStyle: Hashable, Sendable {
  public var foreground: TerminalColor
  public var bold: Bool
  public var italic: Bool
  public var underline: Bool
  public var faint: Bool

  public init(
    foreground: TerminalColor = .default,
    bold: Bool = false,
    italic: Bool = false,
    underline: Bool = false,
    faint: Bool = false
  ) {
    self.foreground = foreground
    self.bold = bold
    self.italic = italic
    self.underline = underline
    self.faint = faint
  }

  public static let plain = TextStyle()

  /// The SGR sequence that selects this style, starting from a full reset so styles never leak.
  var sgr: String {
    var codes: [String] = ["0"]
    if bold { codes.append("1") }
    if faint { codes.append("2") }
    if italic { codes.append("3") }
    if underline { codes.append("4") }
    switch foreground {
      case .default:
        break
      case .palette(let index) where index < 8:
        codes.append(String(30 + Int(index)))
      case .palette(let index) where index < 16:
        codes.append(String(90 + Int(index) - 8))
      case .palette(let index):
        codes.append("38;5;\(index)")
      case .rgb(let r, let g, let b):
        codes.append("38;2;\(r);\(g);\(b)")
    }
    return "\u{1B}[" + codes.joined(separator: ";") + "m"
  }
}

/// Maps token kinds to styles.
///
/// The default theme only uses the 16 ANSI palette colours, so highlighting follows whichever Ghostty
/// theme the surface is configured with (light, dark, or any of the bundled `GhosttyTheme` schemes).
public struct EditorTheme: Hashable, Sendable {
  public var tokenStyles: [SyntaxTokenKind: TextStyle]
  public var lineNumber: TextStyle
  public var currentLineNumber: TextStyle

  public init(
    tokenStyles: [SyntaxTokenKind: TextStyle],
    lineNumber: TextStyle,
    currentLineNumber: TextStyle
  ) {
    self.tokenStyles = tokenStyles
    self.lineNumber = lineNumber
    self.currentLineNumber = currentLineNumber
  }

  public func style(for kind: SyntaxTokenKind) -> TextStyle {
    tokenStyles[kind] ?? .plain
  }

  public static let terminalPalette = EditorTheme(
    tokenStyles: [
      .plain: .plain,
      .comment: TextStyle(foreground: .palette(8), italic: true),
      .entryType: TextStyle(foreground: .palette(5), bold: true),
      .unknownEntryType: TextStyle(foreground: .palette(5), underline: true),
      .citationKey: TextStyle(foreground: .palette(6), bold: true),
      .fieldName: TextStyle(foreground: .palette(4)),
      .unknownFieldName: TextStyle(foreground: .palette(4), italic: true),
      .operatorSymbol: TextStyle(foreground: .palette(3)),
      .punctuation: .plain,
      .delimiter: TextStyle(foreground: .palette(8)),
      .string: TextStyle(foreground: .palette(2)),
      .number: TextStyle(foreground: .palette(3)),
      .macro: TextStyle(foreground: .palette(14)),
      .latexCommand: TextStyle(foreground: .palette(1)),
      .math: TextStyle(foreground: .palette(11)),
      .invalid: TextStyle(foreground: .palette(9), underline: true),
    ],
    lineNumber: TextStyle(foreground: .palette(8)),
    currentLineNumber: TextStyle(bold: true)
  )
}
