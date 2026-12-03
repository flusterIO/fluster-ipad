//
//  chat_library.swift
//  FlusterAI
//
//  The chat page's saved conversations. Stored as one JSON file per conversation in Application
//  Support, on this device only, behind `ChatConversationStore` so a store backed by the
//  Conundrum server (and its vector store) can replace it later without touching the UI.
//

import Foundation
import Observation

/// A saved chat.
public struct ChatConversation: Codable, Identifiable, Hashable, Sendable {
  public let id: UUID
  public var title: String
  public let created: Date
  public var updated: Date
  public var pinned: Bool
  public var messages: [AssistantMessage]

  public init(
    id: UUID = UUID(), title: String = ChatConversation.untitled, created: Date = .now,
    updated: Date = .now, pinned: Bool = false, messages: [AssistantMessage] = []
  ) {
    self.id = id
    self.title = title
    self.created = created
    self.updated = updated
    self.pinned = pinned
    self.messages = messages
  }

  public static let untitled = "New chat"

  /// The last thing said, for the conversation list.
  public var preview: String {
    guard let last = messages.last(where: { !$0.text.isEmpty }) else { return "No messages yet" }
    return last.text.replacingOccurrences(of: "\n", with: " ")
  }
}

/// Where conversations are kept.
public protocol ChatConversationStore: Sendable {
  func loadAll() throws -> [ChatConversation]
  func save(_ conversation: ChatConversation) throws
  func delete(id: UUID) throws
}

/// Conversations as JSON files in Application Support/FlusterAssistant/chats.
public struct LocalChatConversationStore: ChatConversationStore {
  private let directory: URL

  public init(directory: URL? = nil) {
    if let directory {
      self.directory = directory
    } else {
      let support =
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory
      self.directory = support.appendingPathComponent("FlusterAssistant/chats", isDirectory: true)
    }
  }

  private func url(for id: UUID) -> URL {
    directory.appendingPathComponent("\(id.uuidString).json")
  }

  public func loadAll() throws -> [ChatConversation] {
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    let decoder = JSONDecoder()
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    )
    .filter { $0.pathExtension == "json" }
    .compactMap { url in
      // Skip a damaged file rather than losing the whole list.
      try? decoder.decode(ChatConversation.self, from: Data(contentsOf: url))
    }
  }

  public func save(_ conversation: ChatConversation) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONEncoder().encode(conversation).write(to: url(for: conversation.id), options: .atomic)
  }

  public func delete(id: UUID) throws {
    let url = url(for: id)
    if FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
  }
}

/// The list of conversations and which one is open.
@MainActor
@Observable
public final class ChatLibrary {
  public private(set) var conversations: [ChatConversation] = []
  public var selectedId: UUID?

  @ObservationIgnored private let store: any ChatConversationStore

  public init(store: any ChatConversationStore = LocalChatConversationStore()) {
    self.store = store
    do {
      conversations = try store.loadAll()
    } catch {
      print("Couldn't load chats: \(error.localizedDescription)")
    }
    sort()
    selectedId = conversations.first?.id
  }

  public var selected: ChatConversation? {
    selectedId.flatMap { id in conversations.first(where: { $0.id == id }) }
  }

  /// Opens an empty conversation, reusing one that's already empty.
  @discardableResult
  public func newConversation() -> ChatConversation {
    if let empty = conversations.first(where: { $0.messages.isEmpty }) {
      selectedId = empty.id
      return empty
    }
    let conversation = ChatConversation()
    conversations.insert(conversation, at: 0)
    selectedId = conversation.id
    // Not saved until it has a message, so empty chats don't pile up on disk.
    return conversation
  }

  /// Records a conversation's new messages, titling it from its first message.
  public func update(id: UUID, messages: [AssistantMessage]) {
    guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
    var conversation = conversations[index]
    guard conversation.messages != messages else { return }
    conversation.messages = messages
    conversation.updated = .now
    if conversation.title == ChatConversation.untitled,
      let first = messages.first(where: { $0.role == .user })
    {
      conversation.title = Self.title(from: first.text)
    }
    conversations[index] = conversation
    save(conversation)
    sort()
  }

  public func rename(id: UUID, to title: String) {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }) else {
      return
    }
    conversations[index].title = trimmed
    save(conversations[index])
  }

  public func togglePinned(id: UUID) {
    guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
    conversations[index].pinned.toggle()
    save(conversations[index])
    sort()
  }

  public func delete(id: UUID) {
    conversations.removeAll { $0.id == id }
    do {
      try store.delete(id: id)
    } catch {
      print("Couldn't delete chat: \(error.localizedDescription)")
    }
    if selectedId == id {
      selectedId = conversations.first?.id
    }
  }

  private func save(_ conversation: ChatConversation) {
    guard !conversation.messages.isEmpty else { return }
    do {
      try store.save(conversation)
    } catch {
      print("Couldn't save chat: \(error.localizedDescription)")
    }
  }

  private func sort() {
    conversations.sort { a, b in
      if a.pinned != b.pinned { return a.pinned }
      return a.updated > b.updated
    }
  }

  /// The first line of a message, cut to a list-friendly length.
  static func title(from text: String) -> String {
    let line =
      text.split(whereSeparator: \.isNewline).first.map(String.init)?
      .trimmingCharacters(in: .whitespaces) ?? ""
    guard !line.isEmpty else { return ChatConversation.untitled }
    return line.count > 60 ? String(line.prefix(57)) + "…" : line
  }
}
