//
//  helix_input.swift
//  ConundrumEditor
//

import ConundrumEditorCore
import ConundrumHelix

extension EditorInputEvent {
  /// The same event in the form Helix's session accepts. Modifier bits match on both sides
  /// (1 shift, 2 alt, 4 control, 8 command).
  var helixInput: HelixInput? {
    switch self {
      case .key(let key, let modifiers):
        let bits = modifiers.rawValue & 0x0F
        let helixKey: HelixKey
        switch key {
          case .character(let character): helixKey = .character(value: String(character))
          case .enter: helixKey = .enter
          case .tab: helixKey = .tab
          case .backspace: helixKey = .backspace
          case .escape: helixKey = .escape
          case .delete: helixKey = .delete
          case .insert: helixKey = .insert
          case .up: helixKey = .up
          case .down: helixKey = .down
          case .left: helixKey = .left
          case .right: helixKey = .right
          case .home: helixKey = .home
          case .end: helixKey = .end
          case .pageUp: helixKey = .pageUp
          case .pageDown: helixKey = .pageDown
          case .function(let number):
            guard (1...24).contains(number) else { return nil }
            helixKey = .function(number: UInt8(number))
        }
        return .key(key: helixKey, modifiers: bits)
      case .paste(let text):
        return .paste(text: text)
      case .mouse(let mouse):
        let kind: HelixMouseKind
        switch mouse.kind {
          case .press: kind = .press
          case .release: kind = .release
          case .drag: kind = .drag
          case .scrollUp: kind = .scrollUp
          case .scrollDown: kind = .scrollDown
        }
        return .mouse(
          kind: kind,
          button: UInt8(clamping: mouse.button),
          column: UInt16(clamping: max(mouse.column, 0)),
          row: UInt16(clamping: max(mouse.row, 0)),
          modifiers: mouse.modifiers.rawValue & 0x0F
        )
      case .focus(let gained):
        return .focus(gained: gained)
    }
  }
}
