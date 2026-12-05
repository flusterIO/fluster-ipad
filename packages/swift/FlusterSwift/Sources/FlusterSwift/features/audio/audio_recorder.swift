//
//  audio_recorder.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import AVFoundation
import FlusterData
import Foundation
import Observation
import SwiftData

/// Records audio into a note: a lecture, a meeting, a thought.
///
/// Recording runs in the background of the window (see `.audioBar()`), so you can keep writing
/// while it records. "Mark moment" drops an `audio:` link to the current time into the note. When
/// you stop, the recording is saved (`AudioRecordingModel`) with a name like
/// `recording-2026-12-04-1530`, an `Audio` component for it goes into the note, and it's
/// transcribed on device.
@MainActor
@Observable
public final class AudioRecorder {
  public static let shared = AudioRecorder()

  public enum Status: Equatable {
    case idle
    case recording
    case paused
  }

  public private(set) var status: Status = .idle
  /// Seconds recorded so far.
  public private(set) var elapsed: Double = 0
  /// The input level, 0…1, for a meter.
  public private(set) var level: Double = 0
  /// Why recording couldn't start or save, for an alert.
  public var errorMessage: String?

  /// The id the recording will be saved with.
  public private(set) var recordingId: String?
  /// The name it will be saved with (`recording-2026-12-04-1530`), so moments can link to it
  /// while recording. Changed on the Assets page.
  public private(set) var recordingName: String?
  @ObservationIgnored private var recorder: AVAudioRecorder?
  @ObservationIgnored private var fileURL: URL?
  @ObservationIgnored private var noteId: String?
  @ObservationIgnored private var meterTask: Task<Void, Never>?
  /// Where recordings are saved. Set by `.audioBar()`.
  @ObservationIgnored weak var modelContext: ModelContext?

  public init() {}

  public var isActive: Bool { status != .idle }

  // MARK: Recording

  /// Starts recording, or stops and saves the recording in progress.
  public func toggle() async {
    if isActive {
      stop()
    } else {
      await start()
    }
  }

  /// Starts recording, for the note being edited if there is one.
  public func start() async {
    guard status == .idle else { return }
    guard await AVAudioApplication.requestRecordPermission() else {
      errorMessage =
        "Fluster doesn't have access to the microphone. Allow it in System Settings › Privacy & Security › Microphone."
      return
    }
    do {
      #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
        try session.setActive(true)
      #endif
      let id = UUID().uuidString
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).m4a")
      let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44_100,
        AVNumberOfChannelsKey: 1,
        // Speech-quality AAC: about 30 MB an hour.
        AVEncoderBitRateKey: 64_000,
        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
      ]
      let recorder = try AVAudioRecorder(url: url, settings: settings)
      recorder.isMeteringEnabled = true
      guard recorder.record() else {
        errorMessage = "Recording couldn't start. Check that a microphone is connected."
        return
      }
      self.recorder = recorder
      self.fileURL = url
      self.recordingId = id
      self.recordingName = Self.newName(in: modelContext)
      self.noteId = NoteInsertionCenter.shared.activeNoteId
      elapsed = 0
      status = .recording
      startMetering()
    } catch {
      errorMessage = "Recording couldn't start: \(error.localizedDescription)"
    }
  }

  public func pause() {
    guard status == .recording else { return }
    recorder?.pause()
    status = .paused
    level = 0
  }

  public func resume() {
    guard status == .paused else { return }
    recorder?.record()
    status = .recording
  }

  /// Inserts a link to the current moment into the note being edited.
  public func markMoment() {
    guard isActive, let recordingName else { return }
    let link = AudioTime.link(reference: recordingName, at: elapsed)
    NoteInsertionCenter.shared.insert("⏱ \(link) ")
  }

  /// Stops recording, saves it, puts a link to it in the note, and starts transcribing it.
  public func stop() {
    guard isActive, let recorder, let fileURL, let recordingId else { return }
    guard let modelContext else {
      errorMessage = "The recording couldn't be saved: Fluster's library isn't open."
      return
    }
    let duration = recorder.currentTime
    recorder.stop()
    finishSession()
    do {
      let data = try Data(contentsOf: fileURL)
      try? FileManager.default.removeItem(at: fileURL)
      let title = "Recording, " + Date.now.formatted(date: .abbreviated, time: .shortened)
      // Another device may have taken the name while recording; moments already link to it, so
      // it's only changed then.
      let name =
        recordingName.flatMap {
          AudioRecordingModel.isNameAvailable($0, in: modelContext) ? $0 : nil
        } ?? Self.newName(in: modelContext)
      let recording = AudioRecordingModel(
        id: recordingId, name: name, title: title, data: data, duration: max(duration, elapsed),
        noteId: noteId)
      modelContext.insert(recording)
      try? modelContext.save()
      NoteInsertionCenter.shared.insert(recording.component)
      AudioTranscription.shared.transcribe(recordingId: recordingId, in: modelContext)
    } catch {
      errorMessage = "The recording couldn't be saved: \(error.localizedDescription)"
    }
  }

  /// Stops and throws the recording away.
  public func discard() {
    guard isActive else { return }
    recorder?.stop()
    recorder?.deleteRecording()
    finishSession()
  }

  private func finishSession() {
    meterTask?.cancel()
    meterTask = nil
    recorder = nil
    fileURL = nil
    recordingId = nil
    recordingName = nil
    noteId = nil
    status = .idle
    level = 0
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    #endif
  }

  /// `recording-2026-12-04-1530`, free in the library when it's known.
  private static func newName(in modelContext: ModelContext?) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd-HHmm"
    let base = "recording-" + formatter.string(from: .now)
    guard let modelContext else { return base }
    return AudioRecordingModel.availableName(from: base, in: modelContext)
  }

  private func startMetering() {
    meterTask?.cancel()
    meterTask = Task { [weak self] in
      while !Task.isCancelled {
        self?.updateMeter()
        try? await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  private func updateMeter() {
    guard let recorder else { return }
    elapsed = recorder.currentTime
    guard status == .recording else { return }
    recorder.updateMeters()
    // Decibels (-160…0) to a 0…1 level that moves visibly for speech.
    let power = Double(recorder.averagePower(forChannel: 0))
    level = max(0, min(1, (power + 50) / 50))
  }
}
