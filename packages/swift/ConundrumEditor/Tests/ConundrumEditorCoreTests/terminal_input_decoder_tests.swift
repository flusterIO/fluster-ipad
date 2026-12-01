//
//  terminal_input_decoder_tests.swift
//  ConundrumEditor
//

import Testing

@testable import ConundrumEditorCore

struct TerminalInputDecoderTests {
  private func decode(_ chunks: String...) -> [EditorInputEvent] {
    var decoder = TerminalInputDecoder()
    return chunks.flatMap { decoder.decode(Array($0.utf8)) }
  }

  @Test func decodesPrintableTextAndControls() {
    #expect(decode("hé\r\u{7F}\t") == [
      .key(.character("h"), []),
      .key(.character("é"), []),
      .key(.enter, []),
      .key(.backspace, []),
      .key(.tab, []),
    ])
    #expect(decode("\u{1A}") == [.key(.character("z"), .control)])
  }

  @Test func decodesArrowsWithModifiers() {
    #expect(decode("\u{1B}[A\u{1B}OB\u{1B}[1;5C\u{1B}[1;3D") == [
      .key(.up, []),
      .key(.down, []),
      .key(.right, .control),
      .key(.left, .alt),
    ])
    #expect(decode("\u{1B}[3~\u{1B}[5;2~") == [.key(.delete, []), .key(.pageUp, .shift)])
  }

  @Test func decodesEscapeAndAltCombinations() {
    #expect(decode("\u{1B}") == [.key(.escape, [])])
    #expect(decode("\u{1B}b") == [.key(.character("b"), .alt)])
    #expect(decode("\u{1B}\u{7F}") == [.key(.backspace, .alt)])
  }

  @Test func decodesKittyKeys() {
    #expect(decode("\u{1B}[27u\u{1B}[122;9u") == [
      .key(.escape, []),
      .key(.character("z"), .command),
    ])
  }

  @Test func decodesBracketedPasteAcrossChunks() {
    let events = decode("\u{1B}[200~line one\nli", "ne two\u{1B}[2", "01~x")
    #expect(events == [.paste("line one\nline two"), .key(.character("x"), [])])
  }

  @Test func holdsBackSplitSequences() {
    #expect(decode("\u{1B}[1;", "5A") == [.key(.up, .control)])
    // "é" is 0xC3 0xA9; split between chunks.
    var decoder = TerminalInputDecoder()
    #expect(decoder.decode([UInt8]([0x61, 0xC3])) == [.key(.character("a"), [])])
    #expect(decoder.decode([UInt8]([0xA9])) == [.key(.character("é"), [])])
  }

  @Test func decodesSGRMouse() {
    #expect(decode("\u{1B}[<0;10;3M\u{1B}[<0;10;3m\u{1B}[<65;1;1M") == [
      .mouse(EditorMouseEvent(kind: .press, button: 0, row: 2, column: 9)),
      .mouse(EditorMouseEvent(kind: .release, button: 0, row: 2, column: 9)),
      .mouse(EditorMouseEvent(kind: .scrollDown, button: 1, row: 0, column: 0)),
    ])
  }
}
