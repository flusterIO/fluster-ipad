//
//  ghostty_editor_bridge.swift
//  ConundrumEditor
//

import Combine
import ConundrumEditorCore
import Foundation
import GhosttyTerminal

/// Connects an `EditorEngine` to a Ghostty surface through libghostty-spm's `InMemoryTerminalSession`.
///
/// No PTY and no child process: Ghostty's keyboard/mouse bytes come in through the session's `write`
/// closure, get decoded and applied to the engine, and the engine's frame goes back out with `receive(_:)`.
/// That keeps it sandbox-safe on macOS and usable on iPadOS.
@MainActor
final class GhosttyEditorBridge: ObservableObject {
  let terminal: TerminalViewState
  /// Emits the complete text after every edit made in the editor.
  let textChanges = PassthroughSubject<String, Never>()

  private let engine: EditorEngine
  private var session: InMemoryTerminalSession?
  private var decoder = TerminalInputDecoder()
  /// The last text the editor published, so host updates that merely echo it back are ignored.
  private var lastPublishedText: String

  init(
    text: String,
    configuration: EditorConfiguration,
    terminalTheme: TerminalTheme,
    terminalConfiguration: TerminalConfiguration
  ) {
    let engine = EditorEngine(text: text, configuration: configuration)
    self.engine = engine
    self.lastPublishedText = engine.text
    self.terminal = TerminalViewState(theme: terminalTheme, terminalConfiguration: terminalConfiguration)

    // Ghostty calls these from its own threads; hop to the main queue (FIFO, so input order is kept).
    let session = InMemoryTerminalSession(
      write: { [weak self] data in
        guard let bridge = self else { return }
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.receiveInput(data) }
        }
      },
      resize: { [weak self] viewport in
        guard let bridge = self else { return }
        // NOTE: the only place that touches `InMemoryTerminalViewport`'s fields. Its documentation doesn't
        // list them; `columns`/`rows` mirror libghostty's `ghostty_surface_size_s`. Adjust here if they differ.
        let columns = Int(viewport.columns)
        let rows = Int(viewport.rows)
        DispatchQueue.main.async {
          MainActor.assumeIsolated { bridge.resize(columns: columns, rows: rows) }
        }
      }
    )
    self.session = session
    terminal.configuration = TerminalSurfaceOptions(backend: .inMemory(session))
    session.receive(EditorEngine.terminalSetupSequence)
    render()
  }

  // MARK: - Host → editor

  /// Applies a text change made outside the editor. Echoes of the editor's own changes are ignored.
  func applyHostText(_ text: String) {
    guard text != lastPublishedText else { return }
    engine.replaceText(text)
    lastPublishedText = engine.text
    render()
  }

  func configure(_ configuration: EditorConfiguration) {
    guard configuration != engine.configuration else { return }
    engine.configure(configuration)
    render()
  }

  func focus() {
    terminal.requestFocus()
  }

  // MARK: - Ghostty → editor

  private func receiveInput(_ data: Data) {
    let events = decoder.decode(data)
    guard !events.isEmpty else { return }
    var changed = false
    for event in events {
      if engine.handle(event) { changed = true }
    }
    render()
    if changed {
      let text = engine.text
      lastPublishedText = text
      textChanges.send(text)
    }
  }

  private func resize(columns: Int, rows: Int) {
    guard columns > 0, rows > 0 else { return }
    engine.resize(columns: columns, rows: rows)
    render()
  }

  private func render() {
    session?.receive(engine.renderFrame())
  }
}
