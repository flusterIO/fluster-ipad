//
//  audio_player.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import AVFoundation
import FlusterData
import Foundation
import Observation
import SwiftData

/// Plays recordings (`AudioRecordingModel`) opened from notes: the `Audio` component's card and
/// `audio:` links (`[the proof](audio:lecture-4@12:30)`), from a moment when the link names one.
/// Shown by `.audioBar()`.
@MainActor
@Observable
public final class AudioPlayer {
  public static let shared = AudioPlayer()

  /// The recording that's loaded, by id.
  public private(set) var recordingId: String?
  public private(set) var isPlaying = false
  /// Seconds from the start.
  public private(set) var currentTime: Double = 0
  public private(set) var duration: Double = 0
  /// Playback speed: 0.75×, 1×, 1.25×, 1.5×, 2×.
  public var rate: Float = 1 {
    didSet { player?.rate = rate }
  }
  public var errorMessage: String?

  @ObservationIgnored private var player: AVAudioPlayer?
  /// A link opened before the model context was known waits here.
  @ObservationIgnored private var pending: (reference: String, time: Double?)?
  @ObservationIgnored private var tickTask: Task<Void, Never>?
  @ObservationIgnored weak var modelContext: ModelContext?

  public init() {}

  public var isLoaded: Bool { recordingId != nil }

  /// Opens an `audio:` link (`audio:lecture-4@12:30`), playing from its moment. False (and does
  /// nothing) for any other link.
  @discardableResult
  public func open(url: URL) -> Bool {
    guard let reference = AudioLink.reference(from: url) else { return false }
    play(reference: reference, from: AudioLink.time(from: url))
    return true
  }

  /// Plays the recording a note refers to, by name (or database id), from `time` if given.
  public func play(reference: String, from time: Double? = nil) {
    guard let modelContext else {
      pending = (reference, time)
      return
    }
    guard let recording = AudioRecordingModel.lookup(reference, in: modelContext) else {
      errorMessage =
        "There's no recording with the id \"\(reference)\" on this device. Check its id on the Assets page; it may also still be syncing."
      return
    }
    play(recordingId: recording.id, from: time)
  }

  /// Loads a recording (unless it's the one already loaded) and plays it, from `time` if given.
  public func play(recordingId id: String, from time: Double? = nil) {
    guard let modelContext else {
      pending = (id, time)
      return
    }
    if recordingId != id {
      guard let recording = AudioRecordingModel.fetch(id: id, in: modelContext) else {
        errorMessage = "That recording isn't on this device yet. It may still be syncing."
        return
      }
      do {
        #if os(iOS)
          try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
          try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let player = try AVAudioPlayer(data: recording.data)
        player.enableRate = true
        player.rate = rate
        player.prepareToPlay()
        self.player?.stop()
        self.player = player
        recordingId = id
        duration = player.duration
      } catch {
        errorMessage = "The recording couldn't be played: \(error.localizedDescription)"
        return
      }
    }
    if let time {
      seek(to: time)
    }
    resume()
  }

  public func resume() {
    guard let player else { return }
    player.play()
    isPlaying = true
    startTicking()
  }

  public func pause() {
    player?.pause()
    isPlaying = false
    tick()
  }

  public func togglePlayback() {
    isPlaying ? pause() : resume()
  }

  public func seek(to time: Double) {
    guard let player else { return }
    player.currentTime = max(0, min(time, player.duration))
    currentTime = player.currentTime
  }

  /// Jumps by `seconds`, back when negative.
  public func skip(_ seconds: Double) {
    seek(to: currentTime + seconds)
  }

  public func close() {
    player?.stop()
    player = nil
    recordingId = nil
    isPlaying = false
    currentTime = 0
    duration = 0
    tickTask?.cancel()
  }

  /// Called by `.audioBar()` once the model context is known, playing any link opened before.
  func attach(_ modelContext: ModelContext) {
    self.modelContext = modelContext
    if let pending {
      self.pending = nil
      play(reference: pending.reference, from: pending.time)
    }
  }

  private func startTicking() {
    tickTask?.cancel()
    tickTask = Task { [weak self] in
      while !Task.isCancelled {
        self?.tick()
        try? await Task.sleep(for: .milliseconds(200))
      }
    }
  }

  private func tick() {
    guard let player else { return }
    currentTime = player.currentTime
    if !player.isPlaying && isPlaying {
      // Reached the end.
      isPlaying = false
      tickTask?.cancel()
    }
  }
}
