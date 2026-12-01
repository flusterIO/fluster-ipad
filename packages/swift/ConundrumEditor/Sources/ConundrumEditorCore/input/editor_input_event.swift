//
//  editor_input_event.swift
//  ConundrumEditor
//

/// Modifier keys, as encoded by xterm-style terminals (`CSI 1;<1 + bits> X`) and the kitty keyboard protocol.
public struct KeyModifiers: OptionSet, Hashable, Sendable {
  public let rawValue: UInt8
  public init(rawValue: UInt8) { self.rawValue = rawValue }

  public static let shift = KeyModifiers(rawValue: 1 << 0)
  public static let alt = KeyModifiers(rawValue: 1 << 1)
  public static let control = KeyModifiers(rawValue: 1 << 2)
  /// Command on macOS. Only delivered when the terminal uses the kitty keyboard protocol.
  public static let command = KeyModifiers(rawValue: 1 << 3)

  /// Decodes the xterm modifier parameter (`1` means no modifiers).
  init(xtermParameter value: Int) {
    let bits = max(value - 1, 0)
    self.init(rawValue: UInt8(truncatingIfNeeded: bits & 0x0F))
  }
}

public enum EditorKey: Hashable, Sendable {
  case character(Character)
  case enter
  case tab
  case backspace
  case escape
  case delete
  case insert
  case up
  case down
  case left
  case right
  case home
  case end
  case pageUp
  case pageDown
  case function(Int)
}

public struct EditorMouseEvent: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case press
    case release
    case drag
    case scrollUp
    case scrollDown
  }

  public var kind: Kind
  /// 0 = primary, 1 = middle, 2 = secondary.
  public var button: Int
  /// Zero-based screen row.
  public var row: Int
  /// Zero-based screen column.
  public var column: Int
  public var modifiers: KeyModifiers

  public init(kind: Kind, button: Int, row: Int, column: Int, modifiers: KeyModifiers = []) {
    self.kind = kind
    self.button = button
    self.row = row
    self.column = column
    self.modifiers = modifiers
  }
}

/// A decoded unit of terminal input.
public enum EditorInputEvent: Hashable, Sendable {
  case key(EditorKey, KeyModifiers)
  /// A bracketed paste. Arrives as one event regardless of how many lines it holds.
  case paste(String)
  case mouse(EditorMouseEvent)
  case focus(Bool)
}
