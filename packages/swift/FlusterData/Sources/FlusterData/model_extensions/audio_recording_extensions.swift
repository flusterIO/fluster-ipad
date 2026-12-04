//
//  audio_recording_extensions.swift
//  FlusterData
//
//  Created by Andrew on 12/4/26.
//

import Foundation
import SwiftData

/// One timed piece of a recording's transcript: usually a phrase or sentence.
public struct AudioTranscriptSegment: Codable, Hashable, Sendable, Identifiable {
  /// Seconds from the start of the recording.
  public var start: Double
  public var end: Double
  public var text: String

  public var id: Double { start }

  public init(start: Double, end: Double, text: String) {
    self.start = start
    self.end = end
    self.text = text
  }
}

extension AudioRecordingModel {
  /// The timed transcript, in order. Empty until the recording is transcribed.
  public var transcript: [AudioTranscriptSegment] {
    guard let transcriptData else { return [] }
    return (try? JSONDecoder().decode([AudioTranscriptSegment].self, from: transcriptData)) ?? []
  }

  public var isTranscribed: Bool { transcriptData != nil }

  /// Stores a transcript, with its plain text for search.
  public func setTranscript(_ segments: [AudioTranscriptSegment], locale: String?, now: Date = .now) {
    let sorted = segments.sorted { $0.start < $1.start }
    transcriptData = try? JSONEncoder().encode(sorted)
    transcriptText = sorted.map(\.text).joined(separator: " ")
    transcriptLocale = locale
    utime = now
  }

  /// The segment playing at `time` (seconds), or the last one before it.
  public func segment(at time: Double) -> AudioTranscriptSegment? {
    transcript.last { $0.start <= time + 0.05 }
  }

  /// Finds a recording by id.
  public static func fetch(id: String, in modelContext: ModelContext) -> AudioRecordingModel? {
    var descriptor = FetchDescriptor<AudioRecordingModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try? modelContext.fetch(descriptor).first
  }
}

/// Links that play a recording (`AudioRecordingModel`) in Fluster's player, optionally from a
/// moment: `fluster-audio://play?id=<id>&t=<seconds>`. Written into notes as Markdown links, e.g.
/// `[12:34](fluster-audio://play?id=…&t=754)`; the webview containers open them in the player.
public enum FlusterAudioLink {
  public static let scheme = "fluster-audio"

  public static func url(recordingId: String, time: Double? = nil) -> URL? {
    var components = URLComponents()
    components.scheme = scheme
    components.host = "play"
    components.queryItems = [URLQueryItem(name: "id", value: recordingId)]
    if let time {
      components.queryItems?.append(URLQueryItem(name: "t", value: String(Int(max(0, time).rounded(.down)))))
    }
    return components.url
  }

  public static func recordingId(from url: URL) -> String? {
    guard url.scheme?.lowercased() == scheme,
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return nil }
    return components.queryItems?.first(where: { $0.name == "id" })?.value
  }

  /// The moment a link plays from, in seconds.
  public static func time(from url: URL) -> Double? {
    guard recordingId(from: url) != nil,
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let value = components.queryItems?.first(where: { $0.name == "t" })?.value
    else { return nil }
    return Double(value).flatMap { $0 >= 0 ? $0 : nil }
  }
}

/// Times as they're shown and written into notes.
public enum AudioTime {
  /// "4:05", or "1:02:05" past an hour.
  public static func format(_ seconds: Double) -> String {
    let total = Int(max(0, seconds).rounded(.down))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, secs)
      : String(format: "%d:%02d", minutes, secs)
  }

  /// A Markdown link to a moment: `[12:34](fluster-audio://play?id=…&t=754)`.
  public static func link(recordingId: String, at seconds: Double, label: String? = nil) -> String {
    let text = label ?? format(seconds)
    guard let url = FlusterAudioLink.url(recordingId: recordingId, time: seconds) else { return text }
    return "[\(text)](\(url.absoluteString))"
  }
}
