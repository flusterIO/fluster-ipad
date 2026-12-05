//
//  math_shorthand.swift
//  ConundrumEditor
//
//  Created by Andrew on 12/4/26.
//

/// Shorthands for math: in `$…$` or `$$…$$`, typing `**` becomes `^{}` and `__` becomes `_{}`,
/// with the cursor between the braces. Outside math, and after a backslash (`\*`, `\_`), the
/// characters are left as typed.
///
/// The CodeMirror editor (`webview_utils`, `math_shorthand.ts`) does the same, with the same rules.
public enum MathShorthand {
  /// What a doubled character becomes in math: `^` for `*`, `_` for `_`.
  public static func command(for typed: String) -> String? {
    switch typed {
      case "*": "^"
      case "_": "_"
      default: nil
    }
  }

  /// Whether the end of `textBeforeCursor` is inside math: inline `$…$` (one line) or display
  /// `$$…$$` (any number of lines). Code fences and inline code aren't math, and `\$` isn't a
  /// delimiter.
  public static func isInMath(textBeforeCursor: String) -> Bool {
    let lines = textBeforeCursor.split(separator: "\n", omittingEmptySubsequences: false)
    var inFence = false
    var inDisplay = false
    for (index, line) in lines.enumerated() {
      let isLast = index == lines.count - 1
      let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
      if !inDisplay && (trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")) {
        if isLast { return false }
        inFence.toggle()
        continue
      }
      if inFence {
        if isLast { return false }
        continue
      }
      var inInline = false
      var inCode = false
      let characters = Array(line)
      var i = 0
      while i < characters.count {
        let c = characters[i]
        if c == "\\" {
          i += 2
          continue
        }
        if c == "`" && !inInline && !inDisplay {
          inCode.toggle()
        } else if !inCode && c == "$" {
          if i + 1 < characters.count && characters[i + 1] == "$" && !inInline {
            inDisplay.toggle()
            i += 2
            continue
          }
          if !inDisplay { inInline.toggle() }
        }
        i += 1
      }
      if isLast { return !inCode && (inDisplay || inInline) }
    }
    return false
  }
}
