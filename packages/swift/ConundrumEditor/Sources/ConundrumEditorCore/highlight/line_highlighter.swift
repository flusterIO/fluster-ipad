//
//  line_highlighter.swift
//  ConundrumEditor
//

/// The token classes a highlighter can emit. Themes map each one to a `TextStyle`.
public enum SyntaxTokenKind: String, CaseIterable, Hashable, Sendable {
  case plain
  case comment
  /// A known entry type, e.g. `@article`.
  case entryType
  /// An entry type the grammar doesn't recognise.
  case unknownEntryType
  case citationKey
  /// A known field name, e.g. `author`.
  case fieldName
  /// A field name the grammar doesn't recognise.
  case unknownFieldName
  /// `=` and `#`.
  case operatorSymbol
  /// `,`
  case punctuation
  /// Braces, parentheses and quotes that open or close entries and values.
  case delimiter
  case string
  case number
  /// A string macro / abbreviation, e.g. `jan` or a name defined by `@string`.
  case macro
  /// `\emph`, `\&`, ...
  case latexCommand
  case math
  case invalid
}

/// A highlighted range of one line, in `Character` offsets.
public struct SyntaxSpan: Hashable, Sendable {
  public var range: Range<Int>
  public var kind: SyntaxTokenKind

  public init(range: Range<Int>, kind: SyntaxTokenKind) {
    self.range = range
    self.kind = kind
  }
}

/// A grammar that highlights one line at a time, carrying whatever it needs across lines in `State`.
///
/// Line-at-a-time with an explicit state is what makes highlighting incremental: after an edit only the
/// lines from the edit down to the bottom of the viewport are re-lexed.
public protocol LineHighlighter: Sendable {
  associatedtype State: Equatable & Sendable
  var initialState: State { get }
  func highlight(line: String, startingIn state: State) -> (spans: [SyntaxSpan], endState: State)
}

/// Type-erased, cached highlighting for a whole document.
public protocol HighlightCaching: AnyObject {
  /// Call after an edit that starts on `line`: everything from that line down is re-lexed on demand.
  func invalidate(fromLine line: Int)
  func spans(forLine index: Int, in lines: [String]) -> [SyntaxSpan]
}

public final class HighlightCache<Highlighter: LineHighlighter>: HighlightCaching {
  public let highlighter: Highlighter
  /// `startStates[i]` is the lexer state at the start of line `i`.
  private var startStates: [Highlighter.State]
  /// `lineSpans[i]` holds the spans for line `i`. Always `startStates.count - 1` long.
  private var lineSpans: [[SyntaxSpan]] = []

  public init(_ highlighter: Highlighter) {
    self.highlighter = highlighter
    self.startStates = [highlighter.initialState]
  }

  public func invalidate(fromLine line: Int) {
    let keep = max(line, 0)
    if lineSpans.count > keep {
      lineSpans.removeSubrange(keep...)
      startStates.removeSubrange((keep + 1)...)
    }
  }

  public func spans(forLine index: Int, in lines: [String]) -> [SyntaxSpan] {
    guard index >= 0, index < lines.count else { return [] }
    while lineSpans.count <= index {
      let current = lineSpans.count
      let result = highlighter.highlight(line: lines[current], startingIn: startStates[current])
      lineSpans.append(result.spans)
      startStates.append(result.endState)
    }
    return lineSpans[index]
  }
}

public enum HighlighterFactory {
  /// The highlighter for a language, or `nil` when highlighting is off or the language has no grammar yet.
  public static func makeCache(for language: ConundrumEditorLanguage, enabled: Bool) -> (any HighlightCaching)? {
    guard enabled else { return nil }
    switch language {
      case .bib:
        return HighlightCache(BibLaTeXHighlighter())
      case .cdrm:
        // TODO: Conundrum grammar, built on top of a markdown grammar.
        return nil
    }
  }
}
