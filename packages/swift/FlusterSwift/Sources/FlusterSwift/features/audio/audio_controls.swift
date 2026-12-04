//
//  audio_controls.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import SwiftUI

/// A toolbar button that starts recording into the note being edited, or stops and saves the
/// recording in progress. The controls while recording are in `.audioBar()`.
public struct AudioRecordButton: View {
  public init() {}

  public var body: some View {
    let recorder = AudioRecorder.shared
    Button {
      Task { await recorder.toggle() }
    } label: {
      Label(
        recorder.isActive ? "Stop Recording" : "Record Audio",
        systemImage: recorder.isActive ? "stop.circle.fill" : "mic")
    }
    .tint(recorder.isActive ? .red : nil)
    .symbolEffect(.pulse, isActive: recorder.status == .recording)
    .help(recorder.isActive ? "Stop and save the recording (⌥⌘R)" : "Record audio into this note (⌥⌘R)")
  }
}

#if os(macOS)
  /// The Audio menu commands: record, mark a moment and play/pause.
  public struct AudioCommands: Commands {
    public init() {}

    public var body: some Commands {
      CommandMenu("Audio") {
        let recorder = AudioRecorder.shared
        let player = AudioPlayer.shared
        Button(recorder.isActive ? "Stop Recording" : "Record Audio") {
          Task { await recorder.toggle() }
        }
        .keyboardShortcut("r", modifiers: [.command, .option])
        Button("Mark Moment") {
          recorder.markMoment()
        }
        .keyboardShortcut("k", modifiers: [.command, .option])
        .disabled(!recorder.isActive)
        Button(recorder.status == .paused ? "Resume Recording" : "Pause Recording") {
          recorder.status == .paused ? recorder.resume() : recorder.pause()
        }
        .disabled(!recorder.isActive)
        Divider()
        Button(player.isPlaying ? "Pause Playback" : "Play") {
          player.togglePlayback()
        }
        .keyboardShortcut("p", modifiers: [.command, .option])
        .disabled(!player.isLoaded)
        Button("Back 15 Seconds") { player.skip(-15) }
          .disabled(!player.isLoaded)
        Button("Forward 15 Seconds") { player.skip(15) }
          .disabled(!player.isLoaded)
        Button("Close Player") { player.close() }
          .disabled(!player.isLoaded)
      }
    }
  }
#endif
