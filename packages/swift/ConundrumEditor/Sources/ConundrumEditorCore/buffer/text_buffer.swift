//
//  text_buffer.swift
//  ConundrumEditor
//

/// A position in a `TextBuffer`. `column` counts `Character`s (grapheme clusters), not bytes or cells.
public struct TextPosition: Hashable, Comparable, Sendable, CustomStringConvertible {
  public var line: Int
  public var column: Int

  public init(line: Int, column: Int) {
    self.line = line
    self.column = column
  }

  public static let zero = TextPosition(line: 0, column: 0)

  public static func < (lhs: TextPosition, rhs: TextPosition) -> Bool {
    lhs.line == rhs.line ? lhs.column < rhs.column : lhs.line < rhs.line
  }

  public var description: String { "(\(line):\(column))" }
}

/// Line-based text storage. Always holds at least one (possibly empty) line.
///
/// Line endings are normalised to `\n`: `\r\n` and `\r` are read as line breaks and written back as `\n`.
public struct TextBuffer: Equatable, Sendable {
  public private(set) var lines: [String]

  public init(text: String = "") {
    lines = TextBuffer.splitLines(text)
  }

  public init(lines: [String]) {
    self.lines = lines.isEmpty ? [""] : lines
  }

  /// The complete text, joined with `\n`.
  public var text: String { lines.joined(separator: "\n") }

  public var lineCount: Int { lines.count }

  public func line(_ index: Int) -> String { lines[index] }

  /// Number of `Character`s on a line.
  public func lineLength(_ index: Int) -> Int { lines[index].count }

  public var endPosition: TextPosition {
    TextPosition(line: lines.count - 1, column: lines[lines.count - 1].count)
  }

  /// Clamps a position so it points at a valid insertion point.
  public func clamp(_ position: TextPosition) -> TextPosition {
    let line = min(max(position.line, 0), lines.count - 1)
    let column = min(max(position.column, 0), lines[line].count)
    return TextPosition(line: line, column: column)
  }

  /// The character immediately after `position`, or `nil` at the end of a line.
  public func character(at position: TextPosition) -> Character? {
    let p = clamp(position)
    let line = lines[p.line]
    guard p.column < line.count else { return nil }
    return line[line.index(line.startIndex, offsetBy: p.column)]
  }

  /// Inserts `string` at `position` and returns the position just after the inserted text.
  @discardableResult
  public mutating func insert(_ string: String, at position: TextPosition) -> TextPosition {
    let p = clamp(position)
    let line = lines[p.line]
    let splitIndex = line.index(line.startIndex, offsetBy: p.column)
    let before = String(line[..<splitIndex])
    let after = String(line[splitIndex...])
    let parts = TextBuffer.splitLines(string)

    if parts.count == 1 {
      let head = before + parts[0]
      lines[p.line] = head + after
      return clamp(TextPosition(line: p.line, column: head.count))
    }

    var replacement: [String] = [before + parts[0]]
    replacement.append(contentsOf: parts[1..<(parts.count - 1)])
    let last = parts[parts.count - 1]
    replacement.append(last + after)
    lines.replaceSubrange(p.line...p.line, with: replacement)
    return clamp(TextPosition(line: p.line + parts.count - 1, column: last.count))
  }

  /// Deletes the text between two positions (in either order) and returns the start of the deleted range.
  @discardableResult
  public mutating func delete(from a: TextPosition, to b: TextPosition) -> TextPosition {
    let start = clamp(min(a, b))
    let end = clamp(max(a, b))
    guard start != end else { return start }
    let prefix = lines[start.line].prefix(start.column)
    let suffix = lines[end.line].dropFirst(end.column)
    lines.replaceSubrange(start.line...end.line, with: [String(prefix) + String(suffix)])
    return start
  }

  /// Returns the text between two positions (in either order), joined with `\n`.
  public func text(from a: TextPosition, to b: TextPosition) -> String {
    let start = clamp(min(a, b))
    let end = clamp(max(a, b))
    if start.line == end.line {
      return String(lines[start.line].dropFirst(start.column).prefix(end.column - start.column))
    }
    var pieces: [String] = [String(lines[start.line].dropFirst(start.column))]
    if end.line - start.line > 1 {
      pieces.append(contentsOf: lines[(start.line + 1)..<end.line])
    }
    pieces.append(String(lines[end.line].prefix(end.column)))
    return pieces.joined(separator: "\n")
  }

  static func splitLines(_ text: String) -> [String] {
    // "\r\n" is a single grapheme cluster in Swift, so it has to be matched on its own.
    let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
    return parts.isEmpty ? [""] : parts.map(String.init)
  }
}
