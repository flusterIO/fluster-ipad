//
//  editor_engine_tests.swift
//  ConundrumEditor
//

import Testing

@testable import ConundrumEditorCore

struct EditorEngineTests {
  private func makeEngine(_ text: String = "", language: ConundrumEditorLanguage = .bib) -> EditorEngine {
    let engine = EditorEngine(text: text, configuration: EditorConfiguration(language: language))
    engine.resize(columns: 40, rows: 5)
    return engine
  }

  /// Feeds raw terminal bytes, the same way the Ghostty bridge does.
  private func type(_ input: String, into engine: EditorEngine) -> Bool {
    var decoder = TerminalInputDecoder()
    var changed = false
    for event in decoder.decode(Array(input.utf8)) where engine.handle(event) {
      changed = true
    }
    return changed
  }

  @Test func typingUpdatesText() {
    let engine = makeEngine()
    #expect(type("@misc{a,\r  title = {T}", into: engine))
    #expect(engine.text == "@misc{a,\n  title = {T}")
  }

  @Test func newlineKeepsIndentation() {
    let engine = makeEngine("  author = {A},")
    _ = type("\u{1B}[F\r", into: engine)
    #expect(engine.text == "  author = {A},\n  ")
    #expect(engine.cursor == TextPosition(line: 1, column: 2))
  }

  @Test func backspaceJoinsLines() {
    let engine = makeEngine("ab\ncd")
    _ = type("\u{1B}[B\u{1B}[H\u{7F}", into: engine)
    #expect(engine.text == "abcd")
    #expect(engine.cursor == TextPosition(line: 0, column: 2))
  }

  @Test func movementDoesNotChangeText() {
    let engine = makeEngine("abc")
    #expect(!type("\u{1B}[C\u{1B}[C\u{1B}[D", into: engine))
    #expect(engine.cursor == TextPosition(line: 0, column: 1))
  }

  @Test func undoAndRedo() {
    let engine = makeEngine()
    _ = type("hello", into: engine)
    _ = type("\r", into: engine)
    _ = type("world", into: engine)
    #expect(engine.text == "hello\nworld")
    _ = type("\u{1A}", into: engine)  // Ctrl+Z
    #expect(engine.text == "hello\n")
    _ = type("\u{1A}", into: engine)
    #expect(engine.text == "hello")
    _ = type("\u{19}", into: engine)  // Ctrl+Y
    #expect(engine.text == "hello\n")
  }

  @Test func pasteIsInsertedVerbatim() {
    let engine = makeEngine()
    _ = type("\u{1B}[200~line 1\nline 2\u{1B}[201~", into: engine)
    #expect(engine.text == "line 1\nline 2")
    #expect(engine.cursor == TextPosition(line: 1, column: 6))
  }

  @Test func clickPlacesCursor() {
    let engine = makeEngine("first\nsecond")
    // Gutter is 5 cells wide (3 digits + 2 spaces), so screen column 8 is text cell 3 on row 1.
    _ = type("\u{1B}[<0;9;2M", into: engine)
    #expect(engine.cursor == TextPosition(line: 1, column: 3))
  }

  @Test func rendersHighlightedFrame() {
    let engine = makeEngine("@article{key,}")
    let frame = engine.renderFrame()
    #expect(frame.hasPrefix("\u{1B}[?2026h"))
    #expect(frame.hasSuffix("\u{1B}[?2026l"))
    #expect(frame.contains("@article"))
    #expect(frame.contains(TextStyle(foreground: .palette(5), bold: true).sgr))
  }

  @Test func highlightingCanBeTurnedOff() {
    let engine = EditorEngine(
      text: "@article{key,}",
      configuration: EditorConfiguration(language: .bib, syntaxHighlighting: false)
    )
    #expect(!engine.renderFrame().contains(TextStyle(foreground: .palette(5), bold: true).sgr))
  }
}
