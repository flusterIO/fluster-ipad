//
//  math_shorthand_tests.swift
//  ConundrumEditor
//

import Testing

@testable import ConundrumEditorCore

struct MathShorthandTests {
  private func engine(_ text: String) -> EditorEngine {
    let engine = EditorEngine(text: "", configuration: EditorConfiguration(language: .cdrm))
    engine.resize(columns: 80, rows: 10)
    for character in text {
      engine.apply(character == "\n" ? .insertNewline : .insertText(String(character)))
    }
    return engine
  }

  @Test func doubleStarBecomesAPowerInInlineMath() {
    let e = engine("$x**")
    #expect(e.text == "$x^{}")
    #expect(e.cursor == TextPosition(line: 0, column: 4))
    e.apply(.insertText("2"))
    #expect(e.text == "$x^{2}")
  }

  @Test func doubleUnderscoreBecomesASubscriptInDisplayMath() {
    let e = engine("$$\nv__")
    #expect(e.text == "$$\nv_{}")
    #expect(e.cursor == TextPosition(line: 1, column: 3))
  }

  @Test func outsideMathNothingChanges() {
    #expect(engine("**bold**").text == "**bold**")
    #expect(engine("$x$ and __init__").text == "$x$ and __init__")
    #expect(engine("```\n$x**").text == "```\n$x**")
    #expect(engine("`$x**").text == "`$x**")
  }

  @Test func escapedCharactersStay() {
    #expect(engine("$a\\**").text == "$a\\**")
  }

  @Test func onlyConundrumNotes() {
    let e = EditorEngine(text: "", configuration: EditorConfiguration(language: .bib))
    e.apply(.insertText("$"))
    e.apply(.insertText("*"))
    e.apply(.insertText("*"))
    #expect(e.text == "$**")
  }

  @Test func detectsMath() {
    #expect(MathShorthand.isInMath(textBeforeCursor: "Energy $E = mc"))
    #expect(!MathShorthand.isInMath(textBeforeCursor: "Energy $E$ is "))
    #expect(MathShorthand.isInMath(textBeforeCursor: "$$\n\\int_0"))
    #expect(!MathShorthand.isInMath(textBeforeCursor: "$$\nx\n$$\nafter"))
    #expect(!MathShorthand.isInMath(textBeforeCursor: "costs \\$5 and"))
  }
}
