//
//  editor_engine.swift
//  ConundrumEditor
//

/// The editor itself: buffer, cursor, viewport, undo and highlighting, rendered as terminal output.
///
/// It knows nothing about Ghostty. Feed it `EditorInputEvent`s (see `TerminalInputDecoder`) and the grid
/// size, and write `renderFrame()` to any VT-compatible terminal. `ConundrumEditor` wires it to a Ghostty
/// in-memory session.
public final class EditorEngine {
  public private(set) var buffer: TextBuffer
  public private(set) var cursor: TextPosition = .zero
  public private(set) var configuration: EditorConfiguration
  public var inputHandler: any EditorInputHandler

  /// First buffer line shown at the top of the viewport.
  public private(set) var topLine = 0
  /// Horizontal scroll, in cells.
  public private(set) var leftColumn = 0
  public private(set) var columns = 80
  public private(set) var rows = 24
  /// Bumped on every change to the text.
  public private(set) var textVersion = 0

  private var highlighter: (any HighlightCaching)?
  private var preferredCell: Int?
  private var needsFullClear = true

  private struct Snapshot {
    let buffer: TextBuffer
    let cursor: TextPosition
  }

  private enum EditKind {
    case typing
    case deleting
    case other
  }

  private static let undoLimit = 500
  private var undoStack: [Snapshot] = []
  private var redoStack: [Snapshot] = []
  private var lastEditKind: EditKind?
  private var lastEditTime: ContinuousClock.Instant?
  private var cursorAfterLastEdit: TextPosition?

  /// Terminal modes the editor needs: alternate screen, no auto-wrap, bracketed paste, SGR mouse
  /// reporting (click + drag + wheel) and a blinking bar cursor.
  public static let terminalSetupSequence =
    "\u{1B}[?1049h\u{1B}[?7l\u{1B}[?2004h\u{1B}[?1000h\u{1B}[?1002h\u{1B}[?1006h\u{1B}[5 q"

  public init(
    text: String,
    configuration: EditorConfiguration,
    inputHandler: any EditorInputHandler = StandardInputHandler()
  ) {
    self.buffer = TextBuffer(text: text)
    self.configuration = configuration
    self.inputHandler = inputHandler
    self.highlighter = HighlighterFactory.makeCache(
      for: configuration.language, enabled: configuration.syntaxHighlighting)
  }

  /// The complete text of the buffer.
  public var text: String { buffer.text }

  // MARK: - Host-driven changes

  public func configure(_ newConfiguration: EditorConfiguration) {
    guard newConfiguration != configuration else { return }
    let grammarChanged =
      newConfiguration.language != configuration.language
      || newConfiguration.syntaxHighlighting != configuration.syntaxHighlighting
    configuration = newConfiguration
    if grammarChanged {
      highlighter = HighlighterFactory.makeCache(
        for: newConfiguration.language, enabled: newConfiguration.syntaxHighlighting)
    }
    needsFullClear = true
    ensureCursorVisible()
  }

  /// Replaces the whole document (for example when the host loads a different note). Undoable.
  public func replaceText(_ text: String) {
    guard text != buffer.text else { return }
    pushUndo(Snapshot(buffer: buffer, cursor: cursor))
    redoStack.removeAll()
    lastEditKind = nil
    buffer = TextBuffer(text: text)
    cursor = buffer.clamp(cursor)
    textVersion += 1
    highlighter?.invalidate(fromLine: 0)
    preferredCell = nil
    ensureCursorVisible()
  }

  public func resize(columns: Int, rows: Int) {
    self.columns = max(columns, 1)
    self.rows = max(rows, 1)
    needsFullClear = true
    ensureCursorVisible()
  }

  // MARK: - Input

  /// Applies one input event. Returns `true` when the text changed.
  @discardableResult
  public func handle(_ event: EditorInputEvent) -> Bool {
    let commands = inputHandler.commands(for: event)
    var changed = false
    for command in commands {
      if apply(command) { changed = true }
    }
    return changed
  }

  /// Applies one command. Returns `true` when the text changed.
  @discardableResult
  public func apply(_ command: EditorCommand) -> Bool {
    switch command {
      case .insertText(let string):
        guard !string.isEmpty else { return false }
        if expandMathShorthand(string) { return true }
        return replace(cursor, cursor, with: string, kind: string.count == 1 && string != "\n" ? .typing : .other)

      case .insertNewline:
        let line = buffer.line(cursor.line)
        let indent = String(line.prefix(cursor.column).prefix(while: { $0 == " " || $0 == "\t" }))
        return replace(cursor, cursor, with: "\n" + indent, kind: .other)

      case .insertIndent:
        return replace(cursor, cursor, with: configuration.indentUnit, kind: .other)

      case .deleteBackward:
        guard cursor != .zero else { return false }
        return replace(position(after: .left), cursor, with: "", kind: .deleting)

      case .deleteForward:
        guard cursor != buffer.endPosition else { return false }
        return replace(cursor, position(after: .right), with: "", kind: .deleting)

      case .deleteWordBackward:
        return replace(position(after: .wordLeft), cursor, with: "", kind: .other)

      case .deleteWordForward:
        return replace(cursor, position(after: .wordRight), with: "", kind: .other)

      case .deleteToLineStart:
        if cursor.column == 0 { return apply(.deleteBackward) }
        return replace(TextPosition(line: cursor.line, column: 0), cursor, with: "", kind: .other)

      case .deleteToLineEnd:
        let length = buffer.lineLength(cursor.line)
        if cursor.column >= length { return apply(.deleteForward) }
        return replace(cursor, TextPosition(line: cursor.line, column: length), with: "", kind: .other)

      case .move(let motion):
        let isVertical = [.up, .down, .pageUp, .pageDown].contains(motion)
        if !isVertical { preferredCell = nil }
        let page = max(rows - 1, 1)
        if motion == .pageUp { topLine = max(topLine - page, 0) }
        if motion == .pageDown { topLine = min(topLine + page, max(buffer.lineCount - rows, 0)) }
        cursor = position(after: motion)
        ensureCursorVisible()
        return false

      case .scroll(let lines):
        topLine = min(max(topLine + lines, 0), max(buffer.lineCount - 1, 0))
        return false

      case .placeCursor(let row, let screenColumn):
        let line = min(max(topLine + row, 0), buffer.lineCount - 1)
        let cell = leftColumn + max(screenColumn - gutterWidth, 0)
        cursor = TextPosition(line: line, column: column(forCell: cell, onLine: line))
        preferredCell = nil
        ensureCursorVisible()
        return false

      case .undo:
        guard let snapshot = undoStack.popLast() else { return false }
        redoStack.append(Snapshot(buffer: buffer, cursor: cursor))
        restore(snapshot)
        return true

      case .redo:
        guard let snapshot = redoStack.popLast() else { return false }
        pushUndo(Snapshot(buffer: buffer, cursor: cursor))
        restore(snapshot)
        return true
    }
  }

  // MARK: - Shorthands

  /// In a Conundrum note's math, a second `*` turns `**` into `^{}` and a second `_` turns `__`
  /// into `_{}`, leaving the cursor between the braces. See `MathShorthand`.
  private func expandMathShorthand(_ typed: String) -> Bool {
    guard configuration.language == .cdrm, let command = MathShorthand.command(for: typed),
      cursor.column > 0
    else { return false }
    let line = Array(buffer.line(cursor.line))
    guard cursor.column <= line.count, String(line[cursor.column - 1]) == typed else { return false }
    // `\*` and `\_` are escaped characters, not the start of a shorthand.
    if cursor.column > 1 && line[cursor.column - 2] == "\\" { return false }
    let before = buffer.text(from: .zero, to: TextPosition(line: cursor.line, column: cursor.column - 1))
    guard MathShorthand.isInMath(textBeforeCursor: before) else { return false }
    let start = TextPosition(line: cursor.line, column: cursor.column - 1)
    guard replace(start, cursor, with: command + "{}", kind: .typing) else { return false }
    // Between the braces.
    cursor = TextPosition(line: cursor.line, column: cursor.column - 1)
    cursorAfterLastEdit = cursor
    return true
  }

  // MARK: - Editing primitives

  /// Every edit is "replace this range with this text".
  private func replace(_ a: TextPosition, _ b: TextPosition, with string: String, kind: EditKind) -> Bool {
    let start = buffer.clamp(min(a, b))
    let end = buffer.clamp(max(a, b))
    if start == end, string.isEmpty { return false }

    recordUndo(kind)
    var position = buffer.delete(from: start, to: end)
    if !string.isEmpty { position = buffer.insert(string, at: position) }
    cursor = position
    cursorAfterLastEdit = position
    preferredCell = nil
    textVersion += 1
    highlighter?.invalidate(fromLine: start.line)
    ensureCursorVisible()
    return true
  }

  private func recordUndo(_ kind: EditKind) {
    let now = ContinuousClock().now
    let continuesGroup =
      kind != .other
      && kind == lastEditKind
      && cursorAfterLastEdit == cursor
      && (lastEditTime.map { now - $0 < .seconds(1) } ?? false)
    if !continuesGroup { pushUndo(Snapshot(buffer: buffer, cursor: cursor)) }
    redoStack.removeAll()
    lastEditKind = kind
    lastEditTime = now
  }

  private func pushUndo(_ snapshot: Snapshot) {
    undoStack.append(snapshot)
    if undoStack.count > Self.undoLimit { undoStack.removeFirst(undoStack.count - Self.undoLimit) }
  }

  private func restore(_ snapshot: Snapshot) {
    buffer = snapshot.buffer
    cursor = buffer.clamp(snapshot.cursor)
    lastEditKind = nil
    cursorAfterLastEdit = nil
    preferredCell = nil
    textVersion += 1
    highlighter?.invalidate(fromLine: 0)
    ensureCursorVisible()
  }

  // MARK: - Motions

  private func position(after motion: EditorMotion) -> TextPosition {
    let line = cursor.line
    let column = cursor.column
    let length = buffer.lineLength(line)
    let lastLine = buffer.lineCount - 1
    let page = max(rows - 1, 1)

    switch motion {
      case .left:
        if column > 0 { return TextPosition(line: line, column: column - 1) }
        if line > 0 { return TextPosition(line: line - 1, column: buffer.lineLength(line - 1)) }
        return cursor
      case .right:
        if column < length { return TextPosition(line: line, column: column + 1) }
        if line < lastLine { return TextPosition(line: line + 1, column: 0) }
        return cursor
      case .up:
        return line > 0 ? verticalTarget(line - 1) : TextPosition(line: 0, column: 0)
      case .down:
        return line < lastLine ? verticalTarget(line + 1) : TextPosition(line: line, column: length)
      case .pageUp:
        return verticalTarget(max(line - page, 0))
      case .pageDown:
        return verticalTarget(min(line + page, lastLine))
      case .lineStart:
        // "Smart home": first non-blank character, then column 0.
        let indent = buffer.line(line).prefix(while: { $0 == " " || $0 == "\t" }).count
        return TextPosition(line: line, column: column == indent ? 0 : indent)
      case .lineEnd:
        return TextPosition(line: line, column: length)
      case .documentStart:
        return .zero
      case .documentEnd:
        return buffer.endPosition
      case .wordLeft:
        guard column > 0 else { return position(after: .left) }
        let chars = Array(buffer.line(line))
        var i = column
        while i > 0, Self.characterClass(chars[i - 1]) == .space { i -= 1 }
        if i > 0 {
          let kind = Self.characterClass(chars[i - 1])
          while i > 0, Self.characterClass(chars[i - 1]) == kind { i -= 1 }
        }
        return TextPosition(line: line, column: i)
      case .wordRight:
        guard column < length else { return position(after: .right) }
        let chars = Array(buffer.line(line))
        var i = column
        let kind = Self.characterClass(chars[i])
        if kind != .space {
          while i < chars.count, Self.characterClass(chars[i]) == kind { i += 1 }
        }
        while i < chars.count, Self.characterClass(chars[i]) == .space { i += 1 }
        return TextPosition(line: line, column: i)
    }
  }

  private func verticalTarget(_ line: Int) -> TextPosition {
    let cell = preferredCell ?? cellOffset(of: cursor)
    preferredCell = cell
    return TextPosition(line: line, column: column(forCell: cell, onLine: line))
  }

  private enum CharacterClass {
    case space
    case word
    case punctuation
  }

  private static func characterClass(_ c: Character) -> CharacterClass {
    if c.isWhitespace { return .space }
    if c.isLetter || c.isNumber || c == "_" { return .word }
    return .punctuation
  }

  // MARK: - Cells and viewport

  /// Width of the line-number gutter, including one space either side.
  public var gutterWidth: Int {
    guard configuration.showLineNumbers else { return 0 }
    return max(String(buffer.lineCount).count, 3) + 2
  }

  public var textWidth: Int { max(columns - gutterWidth, 1) }

  private func cellWidth(of character: Character, at cell: Int) -> Int {
    if character == "\t" { return configuration.tabWidth - (cell % configuration.tabWidth) }
    return CellWidth.of(character)
  }

  /// Display cell (from the start of the line) where the character at `position` begins.
  public func cellOffset(of position: TextPosition) -> Int {
    var cell = 0
    var index = 0
    for character in buffer.line(position.line) {
      if index >= position.column { break }
      cell += cellWidth(of: character, at: cell)
      index += 1
    }
    return cell
  }

  private func column(forCell target: Int, onLine line: Int) -> Int {
    var cell = 0
    var index = 0
    for character in buffer.line(line) {
      let width = cellWidth(of: character, at: cell)
      if cell + width > target { return index }
      cell += width
      index += 1
    }
    return index
  }

  private func ensureCursorVisible() {
    if cursor.line < topLine {
      topLine = cursor.line
    } else if cursor.line >= topLine + rows {
      topLine = cursor.line - rows + 1
    }
    let cell = cellOffset(of: cursor)
    if cell < leftColumn {
      leftColumn = cell
    } else if cell >= leftColumn + textWidth {
      leftColumn = cell - textWidth + 1
    }
  }

  // MARK: - Rendering

  /// A complete frame as VT output, wrapped in a synchronized update so the terminal never shows a half-drawn screen.
  public func renderFrame() -> String {
    let theme = configuration.theme
    let gutter = gutterWidth
    let digits = max(gutter - 2, 0)
    let width = textWidth

    var out = "\u{1B}[?2026h\u{1B}[?25l"
    if needsFullClear {
      out += "\u{1B}[0m\u{1B}[2J"
      needsFullClear = false
    }

    for row in 0..<rows {
      out += "\u{1B}[\(row + 1);1H"
      let lineIndex = topLine + row
      if lineIndex < buffer.lineCount {
        if gutter > 0 {
          let number = String(lineIndex + 1)
          let style = lineIndex == cursor.line ? theme.currentLineNumber : theme.lineNumber
          out += style.sgr + " " + String(repeating: " ", count: max(digits - number.count, 0)) + number + " "
        }
        renderLine(lineIndex, width: width, theme: theme, into: &out)
      }
      out += "\u{1B}[0m\u{1B}[K"
    }

    let screenRow = cursor.line - topLine
    let screenCell = cellOffset(of: cursor) - leftColumn
    if screenRow >= 0, screenRow < rows, screenCell >= 0, screenCell < width {
      out += "\u{1B}[\(screenRow + 1);\(gutter + screenCell + 1)H\u{1B}[?25h"
    }
    out += "\u{1B}[?2026l"
    return out
  }

  private func renderLine(_ index: Int, width: Int, theme: EditorTheme, into out: inout String) {
    let spans = highlighter?.spans(forLine: index, in: buffer.lines) ?? []
    let visibleStart = leftColumn
    let visibleEnd = leftColumn + width
    var spanIndex = 0
    var currentStyle: TextStyle?
    var cell = 0
    var characterIndex = 0

    for character in buffer.line(index) {
      if cell >= visibleEnd { break }
      let characterWidth = cellWidth(of: character, at: cell)
      defer {
        cell += characterWidth
        characterIndex += 1
      }

      let drawStart = max(cell, visibleStart)
      let drawEnd = min(cell + characterWidth, visibleEnd)
      guard drawEnd > drawStart else { continue }

      while spanIndex < spans.count, spans[spanIndex].range.upperBound <= characterIndex { spanIndex += 1 }
      let kind: SyntaxTokenKind =
        spanIndex < spans.count && spans[spanIndex].range.contains(characterIndex) ? spans[spanIndex].kind : .plain
      let style = theme.style(for: kind)
      if style != currentStyle {
        out += style.sgr
        currentStyle = style
      }

      let isControl = character.unicodeScalars.first.map { $0.value < 0x20 || $0.value == 0x7F } ?? false
      if character == "\t" || drawEnd - drawStart < characterWidth {
        // Tabs, and wide characters cut off by the viewport edge, become spaces.
        out += String(repeating: " ", count: drawEnd - drawStart)
      } else if isControl {
        out += "\u{FFFD}"
      } else {
        out.append(character)
      }
    }
  }
}
