//
//  cell_width.swift
//  ConundrumEditor
//

/// How many terminal cells a character occupies. An approximation of Unicode East Asian Width plus emoji
/// presentation, which is what Ghostty's grapheme clustering uses for the common cases.
enum CellWidth {
  static func of(_ character: Character) -> Int {
    let scalars = character.unicodeScalars
    guard let first = scalars.first else { return 0 }
    if first.value < 0x20 || first.value == 0x7F { return 1 }  // drawn as a replacement glyph
    if scalars.contains(where: { $0.value == 0xFE0F }) { return 2 }  // emoji presentation selector
    if first.properties.isEmojiPresentation { return 2 }
    return isWide(first.value) ? 2 : 1
  }

  private static func isWide(_ value: UInt32) -> Bool {
    switch value {
      case 0x1100...0x115F,  // Hangul Jamo
           0x2E80...0x303E,  // CJK radicals, punctuation
           0x3041...0x33FF,  // Hiragana, Katakana, CJK compatibility
           0x3400...0x4DBF,  // CJK extension A
           0x4E00...0x9FFF,  // CJK unified ideographs
           0xA000...0xA4CF,  // Yi
           0xAC00...0xD7A3,  // Hangul syllables
           0xF900...0xFAFF,  // CJK compatibility ideographs
           0xFE30...0xFE4F,  // CJK compatibility forms
           0xFF00...0xFF60,  // full-width forms
           0xFFE0...0xFFE6,
           0x1F300...0x1F64F,  // pictographs, emoticons
           0x1F900...0x1F9FF,  // supplemental symbols and pictographs
           0x20000...0x3FFFD:  // CJK extensions B+
        return true
      default:
        return false
    }
  }
}
