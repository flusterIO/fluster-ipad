//
//  helix_editor_bridge.swift
//  ConundrumEditor
//

import Combine
import ConundrumEditorCore
import ConundrumHelix
import Foundation
import GhosttyTerminal

/// Vim mode: Helix running in-process (see packages/rust/conundrum_helix), drawn by Ghostty.
///
/// Ghostty's keyboard/mouse bytes are decoded by `TerminalInputDecoder` and sent to Helix as
/// structured events; Helix's VT output goes straight back into the Ghostty session.
@MainActor
final class HelixEditorBridge: ObservableObject {
  let terminal: TerminalViewState
  /// Emits the complete text after every edit made in the editor.
  let textChanges = PassthroughSubject<String, Never>()

  private var terminalSession: InMemoryTerminalSession?
  private var session: HelixSession?
  /// Bumped on every (re)start so callbacks from an old session are ignored.
  private var generation = 0
  private var decoder = TerminalInputDecoder()
  private var currentText: String
  private var lastPublishedText: String
  private var columns: UInt16 = 80
  private var rows: UInt16 = 24
  private var fileExtension: String
  private var helixConfiguration: String

  init(
    text: String,
    language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool,
    helixConfiguration: String,
    terminalTheme: TerminalTheme,
    terminalConfiguration: TerminalConfiguration
  ) {
    self.currentText = text
    self.lastPublishedText = text
    self.fileExtension = Self.fileExtension(for: language, syntaxHighlighting: syntaxHighlighting)
    self.helixConfiguration = helixConfiguration
    self.terminal = TerminalViewState(theme: terminalTheme, terminalConfiguration: terminalConfiguration)

    let terminalSession = InMemoryTerminalSession(
      write: { [weak self] data in
        guard let bridge = self else { return }
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.receiveInput(data) }
        }
      },
      resize: { [weak self] viewport in
        guard let bridge = self else { return }
        let columns = viewport.columns
        let rows = viewport.rows
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.resize(columns: columns, rows: rows) }
        }
      }
    )
    self.terminalSession = terminalSession
    terminal.configuration = TerminalSurfaceOptions(backend: .inMemory(terminalSession))
    start()
  }

  // MARK: - Host → editor

  func applyHostText(_ text: String) {
    guard text != lastPublishedText else { return }
    currentText = text
    lastPublishedText = text
    session?.setText(text: text)
  }

  func configure(
    language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool,
    helixConfiguration: String
  ) {
    let fileExtension = Self.fileExtension(for: language, syntaxHighlighting: syntaxHighlighting)
    guard fileExtension != self.fileExtension || helixConfiguration != self.helixConfiguration
    else { return }
    self.fileExtension = fileExtension
    self.helixConfiguration = helixConfiguration
    restart()
  }

  func stop() {
    generation += 1
    session?.stop()
    session = nil
  }

  // MARK: - Session lifecycle

  private func start() {
    generation += 1
    let generation = self.generation
    guard let terminalSession else { return }
    terminalSession.receive("\u{1B}[0m\u{1B}[2J\u{1B}[H")

    // Callbacks arrive on Helix's thread. Hop to the main queue (FIFO, so output order is kept)
    // and drop anything from a session that has since been stopped or restarted.
    let callbacks = HelixSessionCallbacks(
      onOutput: { [weak self] bytes in
        guard let bridge = self else { return }
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.sessionDidWrite(bytes, generation: generation) }
        }
      },
      onTextChange: { [weak self] text in
        guard let bridge = self else { return }
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.sessionTextDidChange(text, generation: generation) }
        }
      },
      onExit: { [weak self] in
        guard let bridge = self else { return }
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.sessionDidExit(generation: generation) }
        }
      }
    )

    do {
      session = try HelixSession.start(
        options: HelixSessionOptions(
          text: currentText,
          fileExtension: fileExtension,
          runtimeDirectory: Self.runtimeDirectory,
          stateDirectory: Self.stateDirectory,
          configToml: helixConfiguration,
          columns: columns,
          rows: rows
        ),
        delegate: callbacks
      )
    } catch {
      session = nil
      terminalSession.receive(
        "\u{1B}[1;31mCouldn't start Helix:\u{1B}[0m \(error)\r\n"
          + "Switch the keymap away from Vim to use the standard editor.\r\n"
      )
    }
  }

  private func sessionDidWrite(_ bytes: Data, generation: Int) {
    guard generation == self.generation else { return }
    terminalSession?.receive(bytes)
  }

  private func sessionTextDidChange(_ text: String, generation: Int) {
    guard generation == self.generation else { return }
    currentText = text
    if text != lastPublishedText {
      lastPublishedText = text
      textChanges.send(text)
    }
  }

  private func sessionDidExit(generation: Int) {
    // `:q` and friends: come straight back with the current text.
    guard generation == self.generation else { return }
    start()
  }

  private func restart() {
    stop()
    start()
  }

  // MARK: - Ghostty → Helix

  private func receiveInput(_ data: Data) {
    let inputs = decoder.decode(data).compactMap(\.helixInput)
    guard !inputs.isEmpty else { return }
    session?.sendInput(events: inputs)
  }

  private func resize(columns: UInt16, rows: UInt16) {
    guard columns > 0, rows > 0 else { return }
    self.columns = columns
    self.rows = rows
    session?.resize(columns: columns, rows: rows)
  }

  // MARK: - Locations

  private static func fileExtension(
    for language: ConundrumEditorLanguage,
    syntaxHighlighting: Bool
  ) -> String {
    // Helix picks the language (grammar, snippets) from the extension; "txt" means plain text.
    syntaxHighlighting ? language.rawValue : "txt"
  }

  private static var runtimeDirectory: String {
    Bundle.module.url(forResource: "helix-runtime", withExtension: nil)?.path ?? ""
  }

  /// Exports `HELIX_RUNTIME` ahead of Helix. See `ConundrumEditor.prepareProcessEnvironment()`.
  static func exportRuntimeDirectory() {
    let path = runtimeDirectory
    guard !path.isEmpty else { return }
    if let current = getenv("HELIX_RUNTIME"), String(cString: current) == path { return }
    setenv("HELIX_RUNTIME", path, 1)
  }

  private static var stateDirectory: String {
    let caches =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return caches.appendingPathComponent("ConundrumEditor/helix", isDirectory: true).path
  }
}
