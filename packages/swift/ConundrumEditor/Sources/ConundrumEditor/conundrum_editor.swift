//
//  conundrum_editor.swift
//  ConundrumEditor
//

@_exported import ConundrumEditorCore
import GhosttyTerminal
import SwiftUI

/// A text editor drawn by Ghostty.
///
/// It does one job for now: keep `text` in sync with the complete contents of the editor.
///
/// ```swift
/// @State private var source = ""
///
/// ConundrumEditor(text: $source, language: .bib, syntaxHighlighting: true)
/// ```
///
/// Setting `text` from outside replaces the document (undoably). When switching to a different document,
/// give the view a new `.id(...)` as well if you want a fresh cursor and undo history.
public struct ConundrumEditor: View {
  @Binding private var text: String
  private let configuration: EditorConfiguration
  @StateObject private var bridge: GhosttyEditorBridge

  /// - Parameters:
  ///   - text: Updated with the complete text after every edit.
  ///   - language: Which grammar applies to the text.
  ///   - syntaxHighlighting: When `false`, no grammar is loaded.
  ///   - showLineNumbers: Shows a line-number gutter.
  ///   - theme: Token colours. The default uses the terminal's 16 ANSI colours, so it follows `terminalTheme`.
  ///   - terminalTheme: Ghostty's light/dark configuration (background, foreground, palette). Read once.
  ///   - terminalConfiguration: Ghostty settings such as font family and size. Read once.
  public init(
    text: Binding<String>,
    language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool = true,
    showLineNumbers: Bool = true,
    theme: EditorTheme = .terminalPalette,
    terminalTheme: TerminalTheme = .default,
    terminalConfiguration: TerminalConfiguration = TerminalConfiguration()
  ) {
    self.init(
      text: text,
      configuration: EditorConfiguration(
        language: language,
        syntaxHighlighting: syntaxHighlighting,
        showLineNumbers: showLineNumbers,
        theme: theme
      ),
      terminalTheme: terminalTheme,
      terminalConfiguration: terminalConfiguration
    )
  }

  public init(
    text: Binding<String>,
    configuration: EditorConfiguration,
    terminalTheme: TerminalTheme = .default,
    terminalConfiguration: TerminalConfiguration = TerminalConfiguration()
  ) {
    _text = text
    self.configuration = configuration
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

  public var body: some View {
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
  }
}
