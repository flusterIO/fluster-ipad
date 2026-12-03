//
//  conundrum_editor.swift
//  ConundrumEditor
//

@_exported import ConundrumEditorCore
import GhosttyTerminal
import SwiftUI

/// A text editor drawn by Ghostty.
///
/// It keeps `text` in sync with the complete contents of the editor.
///
/// ```swift
/// @State private var source = ""
///
/// ConundrumEditor(text: $source, language: .bib, syntaxHighlighting: true)
/// ConundrumEditor(text: $source, language: .bib, vimMode: true)  // Helix
/// ```
///
/// With `vimMode == false` (the default) this is the built-in modeless editor. With
/// `vimMode == true` the document is edited in [Helix](https://helix-editor.com), running
/// in-process, with BibLaTeX snippets.
///
/// Setting `text` from outside replaces the document (undoably). When switching to a different
/// document, give the view a new `.id(...)` as well if you want a fresh cursor and undo history.
public struct ConundrumEditor: View {
  @Binding private var text: String
  private let configuration: EditorConfiguration
  private let vimMode: Bool
  private let helixConfiguration: String
  private let helixThemes: HelixThemes?
  private let terminalTheme: TerminalTheme
  private let terminalConfiguration: TerminalConfiguration
  private let autofocus: Bool

  /// The Helix `config.toml` used in vim mode unless another is passed. `base16_terminal` uses the
  /// terminal's 16 ANSI colours, so it follows the Ghostty theme like the built-in editor does.
  public static let defaultHelixConfiguration = """
    theme = "base16_terminal"

    [editor]
    mouse = true
    cursorline = true
    bufferline = "never"
    line-number = "absolute"

    [editor.cursor-shape]
    insert = "bar"
    normal = "block"
    select = "underline"
    """

  /// - Parameters:
  ///   - text: Updated with the complete text after every edit.
  ///   - language: Which grammar applies to the text.
  ///   - syntaxHighlighting: When `false`, no grammar is loaded.
  ///   - showLineNumbers: Shows the line-number gutter, in both the built-in editor and Helix.
  ///   - theme: Token colours for the built-in editor. The default uses the terminal's 16 ANSI
  ///     colours, so it follows `terminalTheme`.
  ///   - vimMode: Edit in Helix instead of the built-in modeless editor.
  ///   - helixConfiguration: Helix `config.toml` contents (theme, `[editor]`, `[keys]`) for vim mode.
  ///   - helixThemes: Vim mode's light and dark themes. Replaces the configuration's `theme` and
  ///     matches the terminal background to it (overriding `terminalTheme` in vim mode).
  ///   - terminalTheme: Ghostty's light/dark configuration (background, foreground, palette). Read once.
  ///   - terminalConfiguration: Ghostty settings such as font family and size. Read once.
  ///   - autofocus: Take keyboard focus when the editor appears, so typing goes straight into it.
  public init(
    text: Binding<String>,
    language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool = true,
    showLineNumbers: Bool = true,
    theme: EditorTheme = .terminalPalette,
    vimMode: Bool = false,
    helixConfiguration: String = ConundrumEditor.defaultHelixConfiguration,
    helixThemes: HelixThemes? = nil,
    terminalTheme: TerminalTheme = .default,
    terminalConfiguration: TerminalConfiguration = TerminalConfiguration(),
    autofocus: Bool = true
  ) {
    self.init(
      text: text,
      configuration: EditorConfiguration(
        language: language,
        syntaxHighlighting: syntaxHighlighting,
        showLineNumbers: showLineNumbers,
        theme: theme
      ),
      vimMode: vimMode,
      helixConfiguration: helixConfiguration,
      helixThemes: helixThemes,
      terminalTheme: terminalTheme,
      terminalConfiguration: terminalConfiguration,
      autofocus: autofocus
    )
  }

  public init(
    text: Binding<String>,
    configuration: EditorConfiguration,
    vimMode: Bool = false,
    helixConfiguration: String = ConundrumEditor.defaultHelixConfiguration,
    helixThemes: HelixThemes? = nil,
    terminalTheme: TerminalTheme = .default,
    terminalConfiguration: TerminalConfiguration = TerminalConfiguration(),
    autofocus: Bool = true
  ) {
    _text = text
    self.configuration = configuration
    self.vimMode = vimMode
    self.helixConfiguration = helixConfiguration
    self.helixThemes = helixThemes
    self.terminalTheme = terminalTheme
    self.terminalConfiguration = terminalConfiguration
    self.autofocus = autofocus
  }

  /// `configuration` with the line-number gutter hidden when `showLineNumbers` is false. A
  /// configuration that sets its own `gutters` is left as it is.
  public static func helixConfiguration(_ configuration: String, showLineNumbers: Bool) -> String {
    guard !showLineNumbers, !configuration.contains("gutters") else { return configuration }
    // A one-column spacer keeps the text off the window edge.
    let gutters = #"gutters = ["spacer"]"#
    var lines = configuration.components(separatedBy: "\n")
    if let editorTable = lines.firstIndex(where: {
      $0.trimmingCharacters(in: .whitespaces) == "[editor]"
    }) {
      lines.insert(gutters, at: editorTable + 1)
      return lines.joined(separator: "\n")
    }
    return configuration + "\n[editor]\n" + gutters + "\n"
  }

  @Environment(\.colorScheme) private var colorScheme

  /// The default Helix theme paints its chrome for a dark background. In light mode, swap in
  /// its light variant. Configurations that choose their own theme are left as they are.
  static func helixConfiguration(_ configuration: String, colorScheme: ColorScheme) -> String {
    guard colorScheme == .light else { return configuration }
    return configuration.replacingOccurrences(
      of: #"theme = "base16_terminal""#, with: #"theme = "base16_terminal_light""#)
  }

  /// Vim mode's Helix configuration for the current appearance.
  private var themedHelixConfiguration: String {
    if let helixThemes {
      return helixThemes.helixConfiguration(helixConfiguration, colorScheme: colorScheme)
    }
    return Self.helixConfiguration(helixConfiguration, colorScheme: colorScheme)
  }

  public var body: some View {
    if vimMode {
      HelixEditorView(
        text: $text,
        settings: HelixEditorSettings(
          language: configuration.language,
          syntaxHighlighting: configuration.syntaxHighlighting,
          helixConfiguration: Self.helixConfiguration(
            themedHelixConfiguration,
            showLineNumbers: configuration.showLineNumbers
          )
        ),
        terminalTheme: helixThemes?.terminalTheme ?? terminalTheme,
        terminalConfiguration: terminalConfiguration,
        autofocus: autofocus
      )
      // The terminal reads its theme once; a new pair of themes needs a new terminal.
      .id(helixThemes)
    } else {
      StandardEditorView(
        text: $text,
        configuration: configuration,
        terminalTheme: terminalTheme,
        terminalConfiguration: terminalConfiguration,
        autofocus: autofocus
      )
    }
  }
}

/// The built-in modeless editor.
struct StandardEditorView: View {
  @Binding var text: String
  let configuration: EditorConfiguration
  let autofocus: Bool
  @StateObject private var bridge: GhosttyEditorBridge

  init(
    text: Binding<String>,
    configuration: EditorConfiguration,
    terminalTheme: TerminalTheme,
    terminalConfiguration: TerminalConfiguration,
    autofocus: Bool
  ) {
    _text = text
    self.configuration = configuration
    self.autofocus = autofocus
    let initialText = text.wrappedValue
    _bridge = StateObject(
      wrappedValue: MainActor.assumeIsolated {
        GhosttyEditorBridge(
          text: initialText,
          configuration: configuration,
          terminalTheme: terminalTheme,
          terminalConfiguration: terminalConfiguration
        )
      }
    )
  }

  var body: some View {
    TerminalSurfaceView(context: bridge.terminal)
      .onReceive(bridge.textChanges) { newText in
        if text != newText { text = newText }
      }
      .onChange(of: text) { _, newValue in
        bridge.applyHostText(newValue)
      }
      .onChange(of: configuration) { _, newValue in
        bridge.configure(newValue)
      }
      .onAppear {
        bridge.configure(configuration)
        bridge.applyHostText(text)
      }
      .modifier(FocusTerminalOnAppear(terminal: bridge.terminal, enabled: autofocus))
  }
}

struct HelixEditorSettings: Equatable {
  var language: ConundrumEditorLanguage
  var syntaxHighlighting: Bool
  var helixConfiguration: String
}

/// Vim mode: Helix.
struct HelixEditorView: View {
  @Binding var text: String
  let settings: HelixEditorSettings
  let autofocus: Bool
  @StateObject private var bridge: HelixEditorBridge

  init(
    text: Binding<String>,
    settings: HelixEditorSettings,
    terminalTheme: TerminalTheme,
    terminalConfiguration: TerminalConfiguration,
    autofocus: Bool
  ) {
    _text = text
    self.settings = settings
    self.autofocus = autofocus
    let initialText = text.wrappedValue
    _bridge = StateObject(
      wrappedValue: MainActor.assumeIsolated {
        HelixEditorBridge(
          text: initialText,
          language: settings.language,
          syntaxHighlighting: settings.syntaxHighlighting,
          helixConfiguration: settings.helixConfiguration,
          terminalTheme: terminalTheme,
          terminalConfiguration: terminalConfiguration
        )
      }
    )
  }

  var body: some View {
    TerminalSurfaceView(context: bridge.terminal)
      .onReceive(bridge.textChanges) { newText in
        if text != newText { text = newText }
      }
      .onChange(of: text) { _, newValue in
        bridge.applyHostText(newValue)
      }
      .onChange(of: settings) { _, newValue in
        bridge.configure(
          language: newValue.language,
          syntaxHighlighting: newValue.syntaxHighlighting,
          helixConfiguration: newValue.helixConfiguration
        )
      }
      .onAppear {
        bridge.applyHostText(text)
      }
      .modifier(FocusTerminalOnAppear(terminal: bridge.terminal, enabled: autofocus))
  }
}

/// Gives the editor keyboard focus when it appears, so the user can type straight away, including
/// when they arrive from a search result, the command palette or the dashboard. It asks a second
/// time once whatever brought them here (a sheet, a popover, a navigation transition) has finished
/// closing, since closing one hands focus back to whatever held it before.
private struct FocusTerminalOnAppear: ViewModifier {
  let terminal: TerminalViewState
  let enabled: Bool

  func body(content: Content) -> some View {
    content.task {
      guard enabled else { return }
      terminal.requestFocus()
      try? await Task.sleep(for: .milliseconds(350))
      guard !Task.isCancelled else { return }
      terminal.requestFocus()
    }
  }
}
