//
//  biblatex_highlighter.swift
//  ConundrumEditor
//

/// A line-at-a-time lexer for BibTeX / BibLaTeX.
///
/// Handles `{}`- and `()`-delimited entries, `@string`, `@preamble` and `@comment`, braced and quoted values
/// with nested braces, `#` concatenation, macros, numbers, LaTeX commands and inline math inside values.
/// As BibTeX does, it treats text outside of entries as a comment.
public struct BibLaTeXHighlighter: LineHighlighter {
  public struct State: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
      /// Between entries.
      case top
      /// After `@type`, waiting for `{` or `(`.
      case afterEntryType
      /// After the opener of a regular entry, waiting for the citation key.
      case entryKey
      /// Waiting for a field name (or `,` / the entry's closer).
      case fieldName
      /// After a field name, waiting for `=`.
      case afterFieldName
      /// After `=` (or `#`), waiting for a value part.
      case value
      /// Inside a `{...}` value. `depth` counts open braces.
      case braced
      /// Inside a `"..."` value. `depth` counts open braces inside the quotes.
      case quoted
      /// Inside `@comment{...}`. `depth` counts open delimiters.
      case commentBlock
    }

    public enum EntryKind: Equatable, Sendable {
      case regular
      case string
      case preamble
      case comment
    }

    public var mode: Mode = .top
    public var entryKind: EntryKind = .regular
    /// `}` or `)`, depending on how the current entry was opened.
    public var closer: Character = "}"
    public var depth: Int = 0

    public init() {}
  }

  public init() {}

  public var initialState: State { State() }

  public func highlight(line: String, startingIn state: State) -> (spans: [SyntaxSpan], endState: State) {
    let chars = Array(line)
    let n = chars.count
    var s = state
    var spans: [SyntaxSpan] = []
    var i = 0

    func emit(_ start: Int, _ end: Int, _ kind: SyntaxTokenKind) {
      guard end > start else { return }
      if let last = spans.last, last.kind == kind, last.range.upperBound == start {
        spans[spans.count - 1].range = last.range.lowerBound..<end
      } else {
        spans.append(SyntaxSpan(range: start..<end, kind: kind))
      }
    }

    func isIdentifier(_ c: Character) -> Bool {
      c.isLetter || c.isNumber || c == "_" || c == "-" || c == ":" || c == "." || c == "+" || c == "/"
    }

    func endOfLatexCommand(from start: Int) -> Int {
      var j = start + 1
      guard j < n else { return j }
      if chars[j].isLetter {
        while j < n, chars[j].isLetter { j += 1 }
        return j
      }
      return j + 1
    }

    /// Scans `$...$` starting at the opening `$`. Tracks braces so they still balance against the value.
    func endOfMath(from start: Int, stopAtQuote: Bool) -> Int {
      var j = start + 1
      while j < n {
        let c = chars[j]
        if c == "$" { return j + 1 }
        if c == "\\" {
          j = endOfLatexCommand(from: j)
          continue
        }
        if c == "{" {
          s.depth += 1
        } else if c == "}" {
          if s.mode == .braced, s.depth <= 1 { return j }
          s.depth = max(s.depth - 1, 0)
        } else if stopAtQuote, c == "\"", s.depth == 0 {
          return j
        }
        j += 1
      }
      return n
    }

    func resetToTop() {
      s = State()
    }

    while i < n {
      let c = chars[i]

      if c.isWhitespace,
         s.mode != .braced, s.mode != .quoted, s.mode != .commentBlock
      {
        i += 1
        continue
      }

      switch s.mode {
        case .top:
          if c == "@" {
            var j = i + 1
            while j < n, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" || chars[j] == "-" { j += 1 }
            let name = String(chars[(i + 1)..<j]).lowercased()
            if name.isEmpty {
              emit(i, i + 1, .invalid)
              i += 1
              continue
            }
            emit(i, j, BibLaTeXVocabulary.entryTypes.contains(name) ? .entryType : .unknownEntryType)
            switch name {
              case "string": s.entryKind = .string
              case "preamble": s.entryKind = .preamble
              case "comment": s.entryKind = .comment
              default: s.entryKind = .regular
            }
            s.mode = .afterEntryType
            i = j
          } else {
            var j = i
            while j < n, chars[j] != "@" { j += 1 }
            emit(i, j, .comment)
            i = j
          }

        case .afterEntryType:
          if c == "{" || c == "(" {
            emit(i, i + 1, .delimiter)
            s.closer = c == "{" ? "}" : ")"
            s.depth = 0
            switch s.entryKind {
              case .regular: s.mode = .entryKey
              case .string: s.mode = .fieldName
              case .preamble: s.mode = .value
              case .comment:
                s.mode = .commentBlock
                s.depth = 1
            }
          } else {
            emit(i, i + 1, .invalid)
            resetToTop()
          }
          i += 1

        case .entryKey:
          if c == "," {
            emit(i, i + 1, .punctuation)
            s.mode = .fieldName
            i += 1
          } else if c == s.closer {
            emit(i, i + 1, .delimiter)
            resetToTop()
            i += 1
          } else {
            var j = i
            while j < n, !chars[j].isWhitespace, chars[j] != ",", chars[j] != s.closer { j += 1 }
            emit(i, j, .citationKey)
            i = j
          }

        case .fieldName:
          if c == "," {
            emit(i, i + 1, .punctuation)
            i += 1
          } else if c == s.closer {
            emit(i, i + 1, .delimiter)
            resetToTop()
            i += 1
          } else if c == "%" {
            emit(i, n, .comment)
            i = n
          } else if c == "=" {
            emit(i, i + 1, .operatorSymbol)
            s.mode = .value
            i += 1
          } else if isIdentifier(c) {
            var j = i
            while j < n, isIdentifier(chars[j]) { j += 1 }
            let name = String(chars[i..<j]).lowercased()
            let kind: SyntaxTokenKind
            if s.entryKind == .string {
              kind = .macro
            } else {
              kind = BibLaTeXVocabulary.fieldNames.contains(name) ? .fieldName : .unknownFieldName
            }
            emit(i, j, kind)
            s.mode = .afterFieldName
            i = j
          } else {
            emit(i, i + 1, .invalid)
            i += 1
          }

        case .afterFieldName:
          if c == "=" {
            emit(i, i + 1, .operatorSymbol)
            s.mode = .value
          } else if c == "," {
            emit(i, i + 1, .punctuation)
            s.mode = .fieldName
          } else if c == s.closer {
            emit(i, i + 1, .delimiter)
            resetToTop()
          } else {
            emit(i, i + 1, .invalid)
          }
          i += 1

        case .value:
          if c == "{" {
            emit(i, i + 1, .delimiter)
            s.depth = 1
            s.mode = .braced
            i += 1
          } else if c == "\"" {
            emit(i, i + 1, .delimiter)
            s.depth = 0
            s.mode = .quoted
            i += 1
          } else if c == "#" {
            emit(i, i + 1, .operatorSymbol)
            i += 1
          } else if c == "," {
            emit(i, i + 1, .punctuation)
            s.mode = s.entryKind == .preamble ? .value : .fieldName
            i += 1
          } else if c == s.closer {
            emit(i, i + 1, .delimiter)
            resetToTop()
            i += 1
          } else if c.isASCII, c.isNumber {
            var j = i
            while j < n, chars[j].isASCII, chars[j].isNumber { j += 1 }
            emit(i, j, .number)
            i = j
          } else if isIdentifier(c) {
            var j = i
            while j < n, isIdentifier(chars[j]) { j += 1 }
            emit(i, j, .macro)
            i = j
          } else {
            emit(i, i + 1, .invalid)
            i += 1
          }

        case .braced:
          if c == "\\" {
            let j = endOfLatexCommand(from: i)
            emit(i, min(j, n), .latexCommand)
            i = j
          } else if c == "{" {
            s.depth += 1
            emit(i, i + 1, .string)
            i += 1
          } else if c == "}" {
            s.depth -= 1
            if s.depth <= 0 {
              s.depth = 0
              emit(i, i + 1, .delimiter)
              s.mode = .value
            } else {
              emit(i, i + 1, .string)
            }
            i += 1
          } else if c == "$" {
            let j = endOfMath(from: i, stopAtQuote: false)
            emit(i, j, .math)
            i = j
          } else {
            var j = i
            while j < n, chars[j] != "\\", chars[j] != "{", chars[j] != "}", chars[j] != "$" { j += 1 }
            emit(i, j, .string)
            i = j
          }

        case .quoted:
          if c == "\\" {
            let j = endOfLatexCommand(from: i)
            emit(i, min(j, n), .latexCommand)
            i = j
          } else if c == "{" {
            s.depth += 1
            emit(i, i + 1, .string)
            i += 1
          } else if c == "}" {
            s.depth = max(s.depth - 1, 0)
            emit(i, i + 1, .string)
            i += 1
          } else if c == "\"", s.depth == 0 {
            emit(i, i + 1, .delimiter)
            s.mode = .value
            i += 1
          } else if c == "$" {
            let j = endOfMath(from: i, stopAtQuote: true)
            emit(i, j, .math)
            i = j
          } else {
            var j = i
            while j < n, chars[j] != "\\", chars[j] != "{", chars[j] != "}", chars[j] != "$", chars[j] != "\"" {
              j += 1
            }
            if j == i { j += 1 }  // a lone '"' inside braces
            emit(i, j, .string)
            i = j
          }

        case .commentBlock:
          let opener: Character = s.closer == "}" ? "{" : "("
          var j = i
          var closed = false
          while j < n {
            if chars[j] == opener {
              s.depth += 1
            } else if chars[j] == s.closer {
              s.depth -= 1
              if s.depth <= 0 {
                j += 1
                closed = true
                break
              }
            }
            j += 1
          }
          emit(i, j, .comment)
          if closed { resetToTop() }
          i = j
      }
    }

    return (spans, s)
  }
}
