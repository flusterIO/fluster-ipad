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

  /// The id to embed it by: its name, or its database id before it had one.
  public var reference: String { name ?? id }

  /// Finds a recording by its database id.
  public static func fetch(id: String, in modelContext: ModelContext) -> AudioRecordingModel? {
    var descriptor = FetchDescriptor<AudioRecordingModel>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    return try? modelContext.fetch(descriptor).first
  }

  /// Finds a recording by its name.
  public static func fetch(name: String, in modelContext: ModelContext) -> AudioRecordingModel? {
    let target: String? = name
    var descriptor = FetchDescriptor<AudioRecordingModel>(predicate: #Predicate { $0.name == target })
    descriptor.fetchLimit = 1
    return try? modelContext.fetch(descriptor).first
  }

  /// Finds the recording a note refers to (`<Audio id="…" />`, `audio:…`): by name, then by
  /// database id.
  public static func lookup(_ reference: String, in modelContext: ModelContext) -> AudioRecordingModel? {
    let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return fetch(name: trimmed, in: modelContext) ?? fetch(id: trimmed, in: modelContext)
  }

  /// Whether `name` is free for this recording.
  public static func isNameAvailable(
    _ name: String, excluding recordingId: String? = nil, in modelContext: ModelContext
  ) -> Bool {
    guard let existing = fetch(name: name, in: modelContext) else { return true }
    return existing.id == recordingId
  }

  /// A free name built from `base` (`recording-2026-12-04-1530`), with `-2`, `-3`, … if needed.
  public static func availableName(from base: String, in modelContext: ModelContext) -> String {
    let base = AssetName.sanitized(base, fallback: "recording")
    var candidate = base
    var suffix = 2
    while !isNameAvailable(candidate, in: modelContext) {
      candidate = "\(base)-\(suffix)"
      suffix += 1
    }
    return candidate
  }

  /// The `Audio` component that embeds it.
  public var component: String {
    let title = self.title.replacingOccurrences(of: "\"", with: "'")
    return "<Audio id=\"\(reference)\" title=\"\(title)\" />"
  }
}

/// Asset names: the ids notes embed images and recordings by. Letters, digits, `-` and `_`, the
/// characters Conundrum accepts in `audio:` links.
public enum AssetName {
  public static func isValid(_ name: String) -> Bool {
    !name.isEmpty && name.unicodeScalars.allSatisfy(isAllowed)
  }

  /// `name` with spaces and other characters turned into `-`: "Lecture 4: Entropy" becomes
  /// `lecture-4-entropy`. `fallback` when nothing is left.
  public static func sanitized(_ name: String, fallback: String = "asset") -> String {
    var out = ""
    for scalar in name.lowercased().unicodeScalars {
      if isAllowed(scalar) {
        out.unicodeScalars.append(scalar)
      } else if !out.hasSuffix("-") {
        out += "-"
      }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? fallback : String(trimmed.prefix(64))
  }

  /// Why `name` can't be used, or `nil` if it can.
  public static func problem(with name: String) -> String? {
    if name.isEmpty { return "An id can't be empty." }
    if !isValid(name) { return "Use only letters, digits, - and _." }
    return nil
  }

  private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
    scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
  }
}

/// `audio:` links, which play a recording in Fluster's player, optionally from a moment:
/// `audio:lecture-4@12:30`. Written into notes as Markdown links, e.g.
/// `[12:30](audio:lecture-4@12:30)`; Conundrum parses them, and the webview containers open them
/// with `AudioPlayer.open(url:)`.
public enum AudioLink {
  public static let scheme = "audio"

  /// `audio:<reference>`, with `@<time>` when there's a time.
  public static func string(reference: String, time: Double? = nil) -> String {
    guard let time else { return "\(scheme):\(reference)" }
    return "\(scheme):\(reference)@\(AudioTime.format(time))"
  }

  /// The recording a link refers to.
  public static func reference(from url: URL) -> String? {
    parts(of: url)?.reference
  }

  /// The moment a link plays from, in seconds.
  public static func time(from url: URL) -> Double? {
    parts(of: url)?.time
  }

  private static func parts(of url: URL) -> (reference: String, time: Double?)? {
    let string = url.absoluteString
    guard url.scheme?.lowercased() == scheme,
      let colon = string.firstIndex(of: ":")
    else { return nil }
    let rest = (string[string.index(after: colon)...].removingPercentEncoding ?? "")
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let pieces = rest.split(separator: "@", maxSplits: 1).map(String.init)
    guard let reference = pieces.first, AssetName.isValid(reference) else { return nil }
    return (reference, pieces.count > 1 ? AudioTime.seconds(from: pieces[1]) : nil)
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

  /// A Markdown link to a moment: `[12:34](audio:lecture-4@12:34)`.
  public static func link(reference: String, at seconds: Double, label: String? = nil) -> String {
    let text = label ?? format(seconds)
    return "[\(text)](\(AudioLink.string(reference: reference, time: seconds)))"
  }

  /// Seconds from "4:05" or "1:02:05". `nil` for anything else.
  public static func seconds(from text: String) -> Double? {
    let parts = text.split(separator: ":").map { Int($0) }
    guard (2...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
    let values = parts.compactMap { $0 }
    return Double(values.reduce(0) { $0 * 60 + $1 })
  }
}
