//
//  biblatex_highlighter_tests.swift
//  ConundrumEditor
//

import Testing

@testable import ConundrumEditorCore

struct BibLaTeXHighlighterTests {
  private let highlighter = BibLaTeXHighlighter()

  /// Highlights a document and returns (text, kind) pairs for every non-whitespace span.
  private func tokens(_ source: String) -> [(String, SyntaxTokenKind)] {
    var state = highlighter.initialState
    var result: [(String, SyntaxTokenKind)] = []
    for line in source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
      let chars = Array(line)
      let output = highlighter.highlight(line: line, startingIn: state)
      for span in output.spans {
        let text = String(chars[span.range])
        if !text.allSatisfy(\.isWhitespace) { result.append((text, span.kind)) }
      }
      state = output.endState
    }
    return result
  }

  private func kind(of text: String, in source: String) -> SyntaxTokenKind? {
    tokens(source).first(where: { $0.0 == text })?.1
  }

  @Test func highlightsAnEntry() {
    let source = """
      @article{einstein1905,
        author = {Albert Einstein},
        journaltitle = "Annalen der Physik",
        year = 1905,
        month = jun,
        madeup = {x},
      }
      """
    #expect(kind(of: "@article", in: source) == .entryType)
    #expect(kind(of: "einstein1905", in: source) == .citationKey)
    #expect(kind(of: "author", in: source) == .fieldName)
    #expect(kind(of: "Albert Einstein", in: source) == .string)
    #expect(kind(of: "Annalen der Physik", in: source) == .string)
    #expect(kind(of: "1905", in: source) == .number)
    #expect(kind(of: "jun", in: source) == .macro)
    #expect(kind(of: "madeup", in: source) == .unknownFieldName)
  }

  @Test func carriesNestedBracesAcrossLines() {
    let source = """
      @book{key,
        title = {The {DNA} of
                 \\emph{Things}},
        note = {x}
      }
      """
    #expect(kind(of: "\\emph", in: source) == .latexCommand)
    #expect(kind(of: "note", in: source) == .fieldName)

    var state = highlighter.initialState
    for line in source.split(separator: "\n").map(String.init) {
      state = highlighter.highlight(line: line, startingIn: state).endState
    }
    #expect(state == highlighter.initialState)
  }

  @Test func handlesSpecialEntries() {
    let source = """
      Text outside entries is ignored
      @string{acm = "ACM Press"}
      @comment{ anything {nested} goes }
      @misc(paren, title = {T})
      """
    #expect(kind(of: "Text outside entries is ignored", in: source) == .comment)
    #expect(kind(of: "acm", in: source) == .macro)
    #expect(kind(of: "paren", in: source) == .citationKey)
    #expect(kind(of: "title", in: source) == .fieldName)
    #expect(tokens(source).contains(where: { $0.0.contains("anything") && $0.1 == .comment }))
  }

  @Test func mathKeepsBraceBalance() {
    let source = "@article{k, title = {Energy $E=mc^{2}$ here}, year = 2000}"
    #expect(kind(of: "$E=mc^{2}$", in: source) == .math)
    #expect(kind(of: "year", in: source) == .fieldName)
    #expect(kind(of: "2000", in: source) == .number)
  }
}
