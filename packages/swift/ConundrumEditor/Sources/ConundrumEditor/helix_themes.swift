//
//  helix_themes.swift
//  ConundrumEditor
//

import Foundation
import GhosttyTerminal
import SwiftUI

/// A Helix theme from the bundled runtime (`Resources/helix-runtime/themes`), with the colours
/// the terminal needs to match it.
public struct HelixTheme: Hashable, Sendable {
  /// The theme's file name without `.toml`, e.g. `"dracula"`.
  public var name: String
  /// The theme's `ui.background`, as hex without `#`. Ghostty paints its padding around the text
  /// in this colour, so the edges match the editor.
  public var background: String
  /// The theme's `ui.text`, as hex without `#`.
  public var foreground: String

  public init(name: String, background: String, foreground: String) {
    self.name = name
    self.background = background
    self.foreground = foreground
  }
}

/// The Helix themes vim mode uses in light and dark mode.
public struct HelixThemes: Hashable, Sendable {
  public var light: HelixTheme
  public var dark: HelixTheme

  public init(light: HelixTheme, dark: HelixTheme) {
    self.light = light
    self.dark = dark
  }

  func theme(for colorScheme: ColorScheme) -> HelixTheme {
    colorScheme == .dark ? dark : light
  }

  /// Ghostty's light/dark backgrounds, matched to the two themes. The palettes stay the package
  /// defaults; Helix themes with their own colours don't use them.
  var terminalTheme: TerminalTheme {
    TerminalTheme(
      light: TerminalConfiguration.alabaster.background(light.background).foreground(light.foreground),
      dark: TerminalConfiguration.afterglow.background(dark.background).foreground(dark.foreground)
    )
  }

  /// `configuration` with its `theme = ...` line set to the theme for `colorScheme`.
  func helixConfiguration(_ configuration: String, colorScheme: ColorScheme) -> String {
    let line = #"theme = "\#(theme(for: colorScheme).name)""#
    var lines = configuration.components(separatedBy: "\n")
    if let index = lines.firstIndex(where: {
      $0.trimmingCharacters(in: .whitespaces).hasPrefix("theme ")
        || $0.trimmingCharacters(in: .whitespaces).hasPrefix("theme=")
    }) {
      lines[index] = line
      return lines.joined(separator: "\n")
    }
    return line + "\n" + configuration
  }
}
