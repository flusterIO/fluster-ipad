//
//  assistant_models.swift
//  FlusterAI
//

import ConundrumSwift
import Foundation
import SwiftData

/// A note the assistant found, read or created while answering, shown under its reply.
public struct AssistantSource: Codable, Hashable, Identifiable, Sendable {
  /// The note's id.
  public let id: String
  public let title: String

  public init(id: String, title: String) {
    self.id = id
    self.title = title
  }
}

/// One message in an assistant conversation.
public struct AssistantMessage: Codable, Identifiable, Hashable, Sendable {
  public enum Role: String, Codable, Sendable {
    case user, assistant
  }

  public let id: UUID
  public let role: Role
  public var text: String
  public let date: Date
  /// Notes the reply drew on or created.
  public var sources: [AssistantSource]
  /// What the assistant did along the way ("Read “Lorentz factor”"), in order.
  public var activity: [String]
  /// The reply ended in an error rather than an answer.
  public var failed: Bool
  /// Notes the user attached to this message. Optional so conversations saved before
  /// attachments existed still load.
  public var attachments: [AssistantSource]?

  public init(
    id: UUID = UUID(), role: Role, text: String, date: Date = .now,
    sources: [AssistantSource] = [], activity: [String] = [], failed: Bool = false,
    attachments: [AssistantSource]? = nil
  ) {
    self.id = id
    self.role = role
    self.text = text
    self.date = date
    self.sources = sources
    self.activity = activity
    self.failed = failed
    self.attachments = attachments
  }
}

/// Which model is answering.
public enum AssistantModelKind: String, Sendable {
  /// Apple's server model, through Private Cloud Compute.
  case privateCloudCompute
  /// The on-device Apple Intelligence model.
  case onDevice

  public var displayName: String {
    switch self {
      case .privateCloudCompute: return "Private Cloud Compute"
      case .onDevice: return "On device"
    }
  }
}

/// What the assistant needs from the app it runs in. The app owns navigation and the focused note.
@MainActor
public protocol FlusterAssistantHost: AnyObject, Sendable {
  var modelContext: ModelContext { get }
  /// The note the user is looking at, if any.
  var focusedNoteId: String? { get }
  /// Display settings for compiling notes (theme, color scheme).
  var uiParams: UiParams { get }
  /// Shows a note to the user.
  func openNote(id: String)
  /// Creates, parses and saves a note from Conundrum source, opens it, and returns its id.
  /// Throws when the note can't be created (for example past the free tier's note limit).
  func createNote(markdown: String) async throws -> String
}

/// Saves the conversation between launches. Local to this device.
enum AssistantConversationStore {
  private static var url: URL? {
    guard
      let support = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
      ).first
    else { return nil }
    return support.appendingPathComponent("FlusterAssistant", isDirectory: true)
      .appendingPathComponent("conversation.json")
  }

  static func load() -> [AssistantMessage] {
    guard let url, let data = try? Data(contentsOf: url) else { return [] }
    return (try? JSONDecoder().decode([AssistantMessage].self, from: data)) ?? []
  }

  static func save(_ messages: [AssistantMessage]) {
    guard let url else { return }
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(messages).write(to: url, options: .atomic)
    } catch {
      print("Couldn't save the assistant conversation: \(error.localizedDescription)")
    }
  }
}
