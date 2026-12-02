//
//  code_editor_theme_helix.swift
//  Fluster
//
//  Maps the editor theme settings (shared with the webview editor) to the Helix themes bundled
//  in ConundrumEditor, so the vim-mode editor follows the same light/dark choices.
//

import ConundrumEditor
import FlusterData

extension CodeEditorTheme {
  /// The closest bundled Helix theme. Colours are each theme's `ui.background` / `ui.text`.
  /// Material Light, Xcode Light/Dark and Aura have no Helix equivalent; the nearest is used.
  var helixTheme: HelixTheme {
    switch self {
      case .materialLight:
        HelixTheme(name: "onelight", background: "FAFAFA", foreground: "282C34")
      case .solarizedLight:
        HelixTheme(name: "solarized_light", background: "FDF6E3", foreground: "586E75")
      case .solarizedDark:
        HelixTheme(name: "solarized_dark", background: "002B36", foreground: "93A1A1")
      case .githubLight:
        HelixTheme(name: "github_light", background: "FFFFFF", foreground: "57606A")
      case .aura:
        HelixTheme(name: "poimandres", background: "1B1E28", foreground: "A6ACCD")
      case .tokyoNightDay:
        HelixTheme(name: "tokyonight_day", background: "E1E2E7", foreground: "3760BF")
      case .xcodeLight:
        HelixTheme(name: "github_light", background: "FFFFFF", foreground: "57606A")
      case .dracula:
        HelixTheme(name: "dracula", background: "282A36", foreground: "F8F8F2")
      case .tokyoNight:
        HelixTheme(name: "tokyonight", background: "1A1B26", foreground: "C0CAF5")
      case .materialDark:
        HelixTheme(name: "material_darker", background: "212121", foreground: "B0BEC5")
      case .tokyoNightStorm:
        HelixTheme(name: "tokyonight_storm", background: "24283B", foreground: "C0CAF5")
      case .githubDark:
        HelixTheme(name: "github_dark", background: "0D1117", foreground: "8B949E")
      case .xcodeDark:
        HelixTheme(name: "jetbrains_dark", background: "1E1F22", foreground: "BCBEC4")
    }
  }
}

extension HelixThemes {
  /// The vim-mode themes for the editor theme settings.
  init(light: CodeEditorTheme, dark: CodeEditorTheme) {
    self.init(light: light.helixTheme, dark: dark.helixTheme)
  }
}
