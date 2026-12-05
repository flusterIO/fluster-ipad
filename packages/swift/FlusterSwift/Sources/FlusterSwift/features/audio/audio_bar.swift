//
//  audio_bar.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import FlusterData
import SwiftData
import SwiftUI

extension View {
  /// The recording and playback controls, floating at the bottom of the window while recording
  /// or while a recording is loaded. Add once, at the root of the window.
  public func audioBar() -> some View {
    modifier(AudioBarModifier())
  }
}

private struct AudioBarModifier: ViewModifier {
  @Environment(\.modelContext) private var modelContext

  func body(content: Content) -> some View {
    let recorder = AudioRecorder.shared
    let player = AudioPlayer.shared
    content
      .overlay(alignment: .bottom) {
        VStack(spacing: 8) {
          if player.isLoaded {
            AudioPlayerBar()
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
          if recorder.isActive {
            AudioRecordingBar()
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
        }
        .padding(.bottom, 16)
        .padding(.horizontal, 16)
        .animation(.spring(duration: 0.35, bounce: 0.15), value: recorder.isActive)
        .animation(.spring(duration: 0.35, bounce: 0.15), value: player.isLoaded)
      }
      .task {
        AudioRecorder.shared.modelContext = modelContext
        AudioPlayer.shared.attach(modelContext)
      }
      .alert(
        "Audio",
        isPresented: Binding(
          get: { recorder.errorMessage != nil || player.errorMessage != nil },
          set: {
            if !$0 {
              recorder.errorMessage = nil
              player.errorMessage = nil
            }
          })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(recorder.errorMessage ?? player.errorMessage ?? "")
      }
  }
}

// MARK: - Recording

/// Shown while recording: the time, a level meter, Mark Moment, Pause and Stop.
private struct AudioRecordingBar: View {
  @State private var confirmsDiscard = false
  private var recorder: AudioRecorder { .shared }

  var body: some View {
    HStack(spacing: 14) {
      Circle()
        .fill(recorder.status == .recording ? Color.red : Color.secondary)
        .frame(width: 10, height: 10)
        .symbolEffect(.pulse, isActive: recorder.status == .recording)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text(recorder.status == .recording ? "Recording" : "Paused")
          .font(.caption)
          .foregroundStyle(.secondary)
        Text(AudioTime.format(recorder.elapsed))
          .font(.title3.monospacedDigit().weight(.semibold))
          .contentTransition(.numericText())
      }
      LevelMeter(level: recorder.status == .recording ? recorder.level : 0)
      Divider().frame(height: 28)
      Button {
        recorder.markMoment()
      } label: {
        Label("Mark Moment", systemImage: "flag.fill")
      }
      .help("Put a link to this moment in your note (⌥⌘K)")
      // ⌥⌘K, since ⌥⌘M is Minimize All on the Mac. The Mac has it in the Audio menu.
      #if os(iOS)
        .keyboardShortcut("k", modifiers: [.command, .option])
      #endif
      Button {
        recorder.status == .recording ? recorder.pause() : recorder.resume()
      } label: {
        Label(
          recorder.status == .recording ? "Pause" : "Resume",
          systemImage: recorder.status == .recording ? "pause.fill" : "record.circle")
      }
      Button {
        recorder.stop()
      } label: {
        Label("Stop and Save", systemImage: "stop.fill")
          .foregroundStyle(.red)
      }
      .help("Stop and save the recording to your note")
      Button {
        confirmsDiscard = true
      } label: {
        Label("Discard", systemImage: "trash")
      }
      .help("Stop and throw the recording away")
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.borderless)
    .controlSize(.large)
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
    .glassEffect(.regular, in: .capsule)
    .confirmationDialog("Discard this recording?", isPresented: $confirmsDiscard) {
      Button("Discard Recording", role: .destructive) { recorder.discard() }
    } message: {
      Text("The audio recorded so far is deleted.")
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Recording, \(AudioTime.format(recorder.elapsed))")
  }
}

/// Five bars that light up with the input level.
private struct LevelMeter: View {
  let level: Double

  var body: some View {
    HStack(alignment: .center, spacing: 3) {
      ForEach(0..<5, id: \.self) { index in
        let threshold = Double(index) / 5
        Capsule()
          .fill(level > threshold ? Color.red : Color.secondary.opacity(0.3))
          .frame(width: 4, height: 8 + CGFloat(index) * 4)
      }
    }
    .animation(.easeOut(duration: 0.1), value: level)
    .accessibilityHidden(true)
  }
}

// MARK: - Playback

/// Shown while a recording is loaded: play/pause, skip, a scrubber, speed, the transcript, Link
/// to Moment and close.
private struct AudioPlayerBar: View {
  @Environment(\.modelContext) private var modelContext
  @State private var scrubTime: Double?
  @State private var showsTranscript = false
  private var player: AudioPlayer { .shared }

  private var recording: AudioRecordingModel? {
    player.recordingId.flatMap { AudioRecordingModel.fetch(id: $0, in: modelContext) }
  }

  var body: some View {
    let recording = recording
    // Once per update: the transcript is decoded each time it's read.
    let current = recording?.segment(at: player.currentTime)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 12) {
        Button {
          player.skip(-15)
        } label: {
          Label("Back 15 Seconds", systemImage: "gobackward.15")
        }
        Button {
          player.togglePlayback()
        } label: {
          Label(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill")
            .font(.title3)
        }
        // ⌥Space would steal the non-breaking space from the editor. The Mac has it in the
        // Audio menu.
        #if os(iOS)
          .keyboardShortcut("p", modifiers: [.command, .option])
        #endif
        .help(player.isPlaying ? "Pause (⌥⌘P)" : "Play (⌥⌘P)")
        Button {
          player.skip(15)
        } label: {
          Label("Forward 15 Seconds", systemImage: "goforward.15")
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(recording?.title ?? "Recording")
            .font(.callout.weight(.medium))
            .lineLimit(1)
          if let segment = current {
            Text(segment.text)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .transition(.opacity)
          }
        }
        .frame(minWidth: 120, maxWidth: 320, alignment: .leading)
        Spacer(minLength: 0)
        Menu {
          ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { rate in
            Button {
              player.rate = rate
            } label: {
              if player.rate == rate {
                Label(rateLabel(rate), systemImage: "checkmark")
              } else {
                Text(rateLabel(rate))
              }
            }
          }
        } label: {
          Text(rateLabel(player.rate))
            .font(.caption.monospacedDigit().weight(.semibold))
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Playback speed")
        Button {
          let link = AudioTime.link(reference: recording?.reference ?? "", at: player.currentTime)
          NoteInsertionCenter.shared.insert("⏱ \(link) ")
        } label: {
          Label("Link to This Moment", systemImage: "link.badge.plus")
        }
        .help("Put a link to this moment in your note")
        Button {
          showsTranscript.toggle()
        } label: {
          Label("Transcript", systemImage: "text.bubble")
        }
        .help("Show the transcript")
        .popover(isPresented: $showsTranscript, arrowEdge: .top) {
          if let recording {
            AudioTranscriptView(recording: recording)
          }
        }
        Button {
          player.close()
        } label: {
          Label("Close", systemImage: "xmark")
        }
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      HStack(spacing: 8) {
        Text(AudioTime.format(scrubTime ?? player.currentTime))
        Slider(
          value: Binding(
            get: { scrubTime ?? player.currentTime },
            set: { scrubTime = $0 }),
          in: 0...max(player.duration, 1),
          onEditingChanged: { editing in
          if !editing, let time = scrubTime {
            player.seek(to: time)
            scrubTime = nil
          }
        })
        Text(AudioTime.format(player.duration))
      }
      .font(.caption.monospacedDigit())
      .foregroundStyle(.secondary)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .frame(maxWidth: 640)
    .glassEffect(.regular, in: .rect(cornerRadius: 22))
    .animation(.easeInOut(duration: 0.2), value: current)
  }

  private func rateLabel(_ rate: Float) -> String {
    rate == 1 ? "1×" : "\(rate.formatted(.number.precision(.fractionLength(0...2))))×"
  }
}

// MARK: - Transcript

/// A recording's transcript: tap a line to play from it; its menu links to or quotes it.
struct AudioTranscriptView: View {
  let recording: AudioRecordingModel
  @Environment(\.modelContext) private var modelContext
  private var player: AudioPlayer { .shared }
  private var transcription: AudioTranscription { .shared }

  var body: some View {
    let segments = recording.transcript
    let current = segments.last { $0.start <= player.currentTime + 0.05 }
    Group {
      if transcription.inProgress.contains(recording.id) {
        ProgressView("Transcribing…")
          .padding(40)
      } else if segments.isEmpty {
        ContentUnavailableView {
          Label("No Transcript", systemImage: "text.bubble")
        } description: {
          if let failure = transcription.failures[recording.id] {
            Text(failure)
          } else {
            Text("Transcribe this recording on this device to read and search it.")
          }
        } actions: {
          Button("Transcribe") {
            transcription.transcribe(recordingId: recording.id, in: modelContext)
          }
        }
      } else {
        ScrollViewReader { proxy in
          List(segments) { segment in
            Button {
              player.seek(to: segment.start)
              if !player.isPlaying { player.resume() }
            } label: {
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(AudioTime.format(segment.start))
                  .font(.caption.monospacedDigit())
                  .foregroundStyle(.secondary)
                  .frame(width: 52, alignment: .trailing)
                Text(segment.text)
                  .fontWeight(segment == current ? .semibold : .regular)
                  .foregroundStyle(segment == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                  .frame(maxWidth: .infinity, alignment: .leading)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(segment.id)
            .contextMenu {
              Button("Link to This Moment", systemImage: "link.badge.plus") {
                NoteInsertionCenter.shared.insert(
                  "⏱ " + AudioTime.link(reference: recording.reference, at: segment.start) + " ")
              }
              Button("Quote in Note", systemImage: "text.quote") {
                let link = AudioTime.link(reference: recording.reference, at: segment.start)
                NoteInsertionCenter.shared.insert("> \(segment.text)\n>\n> — \(link)")
              }
            }
          }
          .onChange(of: current?.id) { _, id in
            if let id {
              withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
          }
        }
      }
    }
    .frame(minWidth: 360, idealWidth: 420, minHeight: 300, idealHeight: 460)
  }
}
