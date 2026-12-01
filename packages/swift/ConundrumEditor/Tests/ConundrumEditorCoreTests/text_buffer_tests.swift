//
//  text_buffer_tests.swift
//  ConundrumEditor
//

import Testing

@testable import ConundrumEditorCore

struct TextBufferTests {
  @Test func splitsAndJoinsLines() {
    let buffer = TextBuffer(text: "one\ntwo\r\nthree")
    #expect(buffer.lines == ["one", "two", "three"])
    #expect(buffer.text == "one\ntwo\nthree")
    #expect(TextBuffer(text: "").lines == [""])
    #expect(TextBuffer(text: "a\n").lines == ["a", ""])
  }

  @Test func insertsSingleAndMultiLineText() {
    var buffer = TextBuffer(text: "hello world")
    var end = buffer.insert(", big", at: TextPosition(line: 0, column: 5))
    #expect(buffer.text == "hello, big world")
    #expect(end == TextPosition(line: 0, column: 10))

    end = buffer.insert("\nnew\nlines", at: TextPosition(line: 0, column: 5))
    #expect(buffer.lines == ["hello", "new", "lines, big world"])
    #expect(end == TextPosition(line: 2, column: 5))
  }

  @Test func deletesAcrossLines() {
    var buffer = TextBuffer(text: "abc\ndef\nghi")
    let start = buffer.delete(from: TextPosition(line: 2, column: 1), to: TextPosition(line: 0, column: 1))
    #expect(buffer.text == "ahi")
    #expect(start == TextPosition(line: 0, column: 1))
  }

  @Test func extractsText() {
    let buffer = TextBuffer(text: "abc\ndef\nghi")
    #expect(buffer.text(from: TextPosition(line: 0, column: 1), to: TextPosition(line: 2, column: 2)) == "bc\ndef\ngh")
    #expect(buffer.text(from: TextPosition(line: 1, column: 1), to: TextPosition(line: 1, column: 3)) == "ef")
  }
}
