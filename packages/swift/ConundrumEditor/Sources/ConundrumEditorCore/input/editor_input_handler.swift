//
//  editor_input_handler.swift
//  ConundrumEditor
//

public enum EditorMotion: Hashable, Sendable {
  case left
  case right
  case up
  case down
  case wordLeft
  case wordRight
  case lineStart
  case lineEnd
  case pageUp
  case pageDown
  case documentStart
  case documentEnd
}

/// What the engine can be asked to do. Input handlers translate raw input into these, so a different
/// keymap (vim mode, for one) is a different `EditorInputHandler` rather than a change to the engine.
public enum EditorCommand: Hashable, Sendable {
  case insertText(String)
  /// Inserts a line break and carries the current line's leading whitespace onto the new line.
  case insertNewline
  case insertIndent
  case deleteBackward
  case deleteForward
  case deleteWordBackward
  case deleteWordForward
  case deleteToLineStart
  case deleteToLineEnd
  case move(EditorMotion)
  /// Scrolls the view without moving the cursor. Positive scrolls down.
  case scroll(lines: Int)
  /// Moves the cursor to a zero-based screen cell (gutter included).
  case placeCursor(row: Int, column: Int)
  case undo
  case redo
}

/// Maps decoded input to editor commands. Stateful handlers (modal keymaps) keep their state in the conformer.
public protocol EditorInputHandler: Sendable {
  mutating func commands(for event: EditorInputEvent) -> [EditorCommand]
}

/// The default, modeless keymap.
///
/// Key choices follow what Ghostty sends on macOS by default: Cmd+←/→ arrive as Ctrl+A/E, Option+←/→ as
/// Alt+B/F, and Cmd+Backspace as Ctrl+U. Command-key shortcuts themselves (Cmd+Z and friends) are normally
/// taken by the host app's menus before they reach the terminal, so undo/redo are bound to Ctrl+Z / Ctrl+Y.
public struct StandardInputHandler: EditorInputHandler {
  public init() {}

  public mutating func commands(for event: EditorInputEvent) -> [EditorCommand] {
    switch event {
      case .paste(let text):
        return [.insertText(text)]
      case .focus:
        return []
      case .mouse(let mouse):
        switch mouse.kind {
          case .press, .drag:
            return mouse.button == 0 ? [.placeCursor(row: mouse.row, column: mouse.column)] : []
          case .release:
            return []
          case .scrollUp:
            return [.scroll(lines: -3)]
          case .scrollDown:
            return [.scroll(lines: 3)]
        }
      case .key(let key, let modifiers):
        return commands(for: key, modifiers: modifiers)
    }
  }

  private func commands(for key: EditorKey, modifiers: KeyModifiers) -> [EditorCommand] {
    let word = modifiers.contains(.alt) || modifiers.contains(.control)
    switch key {
      case .character(let character):
        if modifiers.contains(.control) {
          switch character.lowercased() {
            case "a": return [.move(.lineStart)]
            case "e": return [.move(.lineEnd)]
            case "b": return [.move(.left)]
            case "f": return [.move(.right)]
            case "p": return [.move(.up)]
            case "n": return [.move(.down)]
            case "d": return [.deleteForward]
            case "h": return [.deleteBackward]
            case "w": return [.deleteWordBackward]
            case "u": return [.deleteToLineStart]
            case "k": return [.deleteToLineEnd]
            case "z": return modifiers.contains(.shift) ? [.redo] : [.undo]
            case "y": return [.redo]
            default: return []
          }
        }
        if modifiers.contains(.command) {
          switch character.lowercased() {
            case "z": return modifiers.contains(.shift) ? [.redo] : [.undo]
            default: return []
          }
        }
        if modifiers.contains(.alt) {
          switch character {
            case "b": return [.move(.wordLeft)]
            case "f": return [.move(.wordRight)]
            case "d": return [.deleteWordForward]
            default: break
          }
        }
        return [.insertText(String(character))]
      case .enter:
        return [.insertNewline]
      case .tab:
        return modifiers.contains(.shift) ? [] : [.insertIndent]
      case .backspace:
        if modifiers.contains(.command) { return [.deleteToLineStart] }
        return word ? [.deleteWordBackward] : [.deleteBackward]
      case .delete:
        return word ? [.deleteWordForward] : [.deleteForward]
      case .left:
        return [.move(word ? .wordLeft : .left)]
      case .right:
        return [.move(word ? .wordRight : .right)]
      case .up:
        return modifiers.contains(.control) ? [.scroll(lines: -1)] : [.move(.up)]
      case .down:
        return modifiers.contains(.control) ? [.scroll(lines: 1)] : [.move(.down)]
      case .home:
        return [.move(modifiers.contains(.control) ? .documentStart : .lineStart)]
      case .end:
        return [.move(modifiers.contains(.control) ? .documentEnd : .lineEnd)]
      case .pageUp:
        return [.move(.pageUp)]
      case .pageDown:
        return [.move(.pageDown)]
      case .escape, .insert, .function:
        return []
    }
  }
}
