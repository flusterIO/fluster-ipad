//
//  audio_transcription.swift
//  FlusterSwift
//
//  Created by Andrew on 12/4/26.
//

import AVFoundation
import FlusterData
import Foundation
import Observation
import Speech
import SwiftData

/// Transcribes recordings on device with Apple's `SpeechAnalyzer` and `SpeechTranscriber`
/// (macOS and iPadOS 26), storing timed segments on the recording.
///
/// The first transcription in a language may download Apple's speech model for it.
@MainActor
@Observable
public final class AudioTranscription {
  public static let shared = AudioTranscription()

  /// Recordings being transcribed now, by id.
  public private(set) var inProgress: Set<String> = []
  /// Why a recording couldn't be transcribed, by id.
  public private(set) var failures: [String: String] = [:]

  public init() {}

  /// Transcribes a recording in the background, unless it's already being transcribed.
  public func transcribe(recordingId: String, in modelContext: ModelContext) {
    guard !inProgress.contains(recordingId),
      let recording = AudioRecordingModel.fetch(id: recordingId, in: modelContext)
    else { return }
    inProgress.insert(recordingId)
    failures[recordingId] = nil
    let data = recording.data
    let fileExtension = recording.fileExtension
    Task {
      defer { inProgress.remove(recordingId) }
      do {
        let (segments, locale) = try await Self.transcribe(data: data, fileExtension: fileExtension)
        // Refetched: the recording may have changed (or been deleted) while transcribing.
        guard let recording = AudioRecordingModel.fetch(id: recordingId, in: modelContext) else { return }
        recording.setTranscript(segments, locale: locale)
        try? modelContext.save()
      } catch {
        failures[recordingId] = error.localizedDescription
      }
    }
  }

  /// The transcript of an audio file's bytes, and the language it was transcribed in.
  nonisolated static func transcribe(data: Data, fileExtension: String) async throws
    -> ([AudioTranscriptSegment], String)
  {
    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else {
      throw TranscriptionError.unsupportedLanguage(Locale.current.identifier)
    }
    let transcriber = SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [],
      attributeOptions: [.audioTimeRange])
    // Downloads the language's model the first time; does nothing once it's installed.
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await request.downloadAndInstall()
    }

    // The analyzer reads from a file.
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try AVAudioFile(forReading: url)

    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let collector = Task {
      var segments: [AudioTranscriptSegment] = []
      for try await result in transcriber.results {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { continue }
        segments.append(
          AudioTranscriptSegment(
            start: result.range.start.seconds, end: result.range.end.seconds, text: text))
      }
      return segments
    }
    if let lastSample = try await analyzer.analyzeSequence(from: file) {
      try await analyzer.finalizeAndFinish(through: lastSample)
    } else {
      await analyzer.cancelAndFinishNow()
    }
    let segments = try await collector.value
    return (segments, locale.identifier(.bcp47))
  }

  enum TranscriptionError: LocalizedError {
    case unsupportedLanguage(String)

    var errorDescription: String? {
      switch self {
        case .unsupportedLanguage(let id):
          "Transcription isn't available for this device's language (\(id))."
      }
    }
  }
}
